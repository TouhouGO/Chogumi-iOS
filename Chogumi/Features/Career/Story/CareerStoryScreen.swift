import ChogumiModel
import ChogumiUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 「我的生涯」故事式回顾全屏播放器：
/// - 承载顶部进度条、章节名与液态玻璃分享/关闭按钮、状态栏明暗跟随、长按暂停与下滑关闭；
/// - 实现 120Hz 平面水平视差交互翻页与常驻三槽预热舞台（左右滑 1:1 跟手、轻点左 30% / 右 70% 切页，减弱动态退化为 0.26s 纯透明度淡变）；
/// - 完整支持 VoiceOver 朗读与无障碍大字号降级。
struct CareerStoryScreen: View {
    let usesSystemZoomDismiss: Bool
    let onClose: () -> Void
    private let container: AppContainer

    @State private var model: CareerStoryViewModel

    // 交互手势与平面视差转场状态（UIKit 桥接手势在 cancelled/failed 时自动安全复位）
    @State private var parallaxTransition: ParallaxTransition?
    @State private var transitionSettleTask: Task<Void, Never>?
    @State private var transitionGeneration: UInt64 = 0
    @State private var dismissOffsetY: CGFloat = 0
    @State private var activeGestureAxis: GestureAxis = .undecided
    @State private var lastHoldEndedAt: Date = .distantPast
    @State private var isHoldGestureActive: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    private enum GestureAxis {
        case undecided
        case horizontalParallax
        case verticalDismiss
    }

    private struct ParallaxTransition: Equatable {
        let fromIndex: Int
        let toIndex: Int
        /// `+1` 向右推进下一章，`-1` 向左返回上一章。
        let direction: Int
        /// 跟手阶段实时写入 `[0, 1]`；自动或松手动画阶段作为缓动起点进度。
        var startProgress: Double
        /// 离场章在转场起点冻结的累计播放秒数。
        let outgoingFrozenElapsed: Double
        /// 入场章在提交动画起点承接的基准秒数。
        var commitBaseElapsed: Double
        /// 非交互动画的墙钟锚点；跟手阶段为 `nil`。
        var animationStartDate: Date?
        var isInteractive: Bool
        var isCancelling: Bool
        var targetDuration: Double
    }

    private struct ResolvedParallaxState: Equatable {
        let fromIndex: Int
        let toIndex: Int
        let direction: Int
        let outgoingFrozenElapsed: Double
        let isInteractive: Bool
        let isCancelling: Bool
        let kinematics: CareerStoryParallaxKinematics
    }

    private struct DeckSlot: Identifiable {
        let id: String
        let index: Int
        let chapter: CareerStoryChapterID
    }

    private struct SlotPresentation {
        let phaseOverride: CareerStoryPhase?
        let elapsedOverride: Double
        let offsetX: CGFloat
        let backdropVeilOpacity: Double
        let opacity: Double
        let zIndex: Double
        let allowsHitTesting: Bool
        let accessibilityHidden: Bool
    }

    init(
        userKey: String,
        displayName: String,
        container: AppContainer,
        usesSystemZoomDismiss: Bool = false,
        onClose: @escaping () -> Void
    ) {
        self.container = container
        self.usesSystemZoomDismiss = usesSystemZoomDismiss
        self.onClose = onClose
        self._model = State(
            initialValue: CareerStoryViewModel(
                userKey: userKey,
                displayName: displayName,
                container: container
            )
        )
    }

    #if DEBUG
    init(
        previewModel: CareerStoryViewModel,
        container: AppContainer,
        usesSystemZoomDismiss: Bool = false,
        onClose: @escaping () -> Void = {}
    ) {
        self.container = container
        self.usesSystemZoomDismiss = usesSystemZoomDismiss
        self.onClose = onClose
        self._model = State(initialValue: previewModel)
    }
    #endif

    private var shouldUseSystemZoomDismiss: Bool {
        usesSystemZoomDismiss && !reduceMotion
    }

    private var isShareActive: Bool {
        model.isPreparingShare || model.sharePayload != nil
    }

    private var autoAdvancePolicyEnabled: Bool {
        !reduceMotion && !voiceOverEnabled && !dynamicTypeSize.isAccessibilitySize
    }

    private var needsFrameClock: Bool {
        guard scenePhase == .active else { return false }
        if let trans = parallaxTransition, !trans.isInteractive {
            return true
        }
        return model.phase == .entering
            && !model.isPaused
            && model.runAnchorDate != nil
            && !isShareActive
            && !reduceMotion
            && parallaxTransition == nil
    }

    private var statusBarChapter: CareerStoryChapterID {
        if let trans = parallaxTransition,
           trans.isInteractive,
           trans.startProgress > 0.5,
           model.availableChapters.indices.contains(trans.toIndex) {
            return model.availableChapters[trans.toIndex]
        }
        return model.currentChapter ?? .opening
    }

    private var effectiveStatusBarScheme: ColorScheme? {
        switch model.statsLoad {
        case .pending:
            return .dark
        case .failed:
            return container.preferredColorScheme
        case .ready(let statistics, _):
            if statistics.overall.totalCount == 0 || model.availableChapters.isEmpty {
                return container.preferredColorScheme
            }
            let chapter = statusBarChapter
            return CareerStoryTheme.statusBarScheme(
                for: chapter,
                isDaytimeWatchHours: model.isDaytimeWatchHours(for: chapter)
            )
        }
    }

    var body: some View {
        ZStack {
            CareerStoryTheme.stageBackdrop
                .ignoresSafeArea()

            switch model.statsLoad {
            case .pending:
                loadingStage
            case .failed(let failure):
                failedStage(failure: failure)
            case .ready(let statistics, _):
                if statistics.overall.totalCount == 0 || model.availableChapters.isEmpty {
                    emptyStage
                } else {
                    playerStage(statistics: statistics)
                }
            }
        }
        .modifier(StoryStatusBarSchemeModifier(scheme: effectiveStatusBarScheme))
        .statusBarHidden(false)
        .sensoryFeedback(.selection, trigger: model.hapticSelectionTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: model.hapticPostmarkTrigger)
        .sensoryFeedback(.impact(weight: .heavy), trigger: model.hapticSealTrigger)
        .sheet(item: $model.sharePayload) { payload in
            CareerStoryActivitySheet(image: payload.image)
                .presentationDetents([.medium, .large])
        }
        .onAppear {
            model.setSceneActive(scenePhase == .active)
        }
        .task {
            model.setSceneActive(scenePhase == .active)
            model.onAutoAdvance = {
                guard parallaxTransition == nil,
                      activeGestureAxis == .undecided,
                      dismissOffsetY == 0,
                      !isShareActive else {
                    return
                }
                triggerStep(delta: 1)
            }
            model.updateAutoAdvancePolicy(
                enabled: autoAdvancePolicyEnabled,
                reduceMotion: reduceMotion
            )
            model.startIfNeeded(reduceMotion: reduceMotion)
        }
        .onChange(of: scenePhase) { _, nextPhase in
            model.setSceneActive(nextPhase == .active)
        }
        .onDisappear {
            cancelTransitionSettleTask()
            model.onAutoAdvance = nil
            model.cancelActiveTasks()
        }
        .onChange(of: container.sessionState) { _, _ in
            resetTransientInteractionState()
            model.handleSessionChange(reduceMotion: reduceMotion)
        }
        .onChange(of: reduceMotion) { _, isReduced in
            if isReduced {
                cancelTransitionSettleTask()
                if let trans = parallaxTransition, !trans.isCancelling {
                    parallaxTransition = nil
                    model.commitChapterIndex(trans.toIndex, initialElapsed: 60.0, reduceMotion: true)
                } else {
                    parallaxTransition = nil
                    model.settleImmediately()
                }
            } else {
                model.updateAutoAdvancePolicy(
                    enabled: autoAdvancePolicyEnabled,
                    reduceMotion: false
                )
            }
        }
        .onChange(of: autoAdvancePolicyEnabled) { _, isEnabled in
            model.updateAutoAdvancePolicy(enabled: isEnabled, reduceMotion: reduceMotion)
        }
        .onChange(of: shouldUseSystemZoomDismiss) { _, isSystemZoom in
            if isSystemZoom {
                if activeGestureAxis == .verticalDismiss {
                    activeGestureAxis = .undecided
                    model.setVerticalDismissDragging(false)
                    model.setPaused(false)
                }
                dismissOffsetY = 0
            }
        }
        .onChange(of: isHoldGestureActive) { wasHolding, isHolding in
            if isHolding {
                if activeGestureAxis == .undecided && parallaxTransition == nil {
                    model.setPaused(true)
                }
            } else if wasHolding {
                lastHoldEndedAt = Date()
                if activeGestureAxis == .undecided && parallaxTransition == nil {
                    model.setPaused(false)
                }
            }
        }
    }

    // MARK: - 主播放器舞台（单遍 120Hz TimelineView 求值，零逐帧状态写入）

    private func playerStage(statistics: CareerStatistics) -> some View {
        GeometryReader { safeProxy in
            let topSafe = safeProxy.safeAreaInsets.top

            GeometryReader { fullProxy in
                let width = max(1, fullProxy.size.width)
                let effectiveDismissOffsetY: CGFloat = shouldUseSystemZoomDismiss ? 0 : dismissOffsetY
                let dismissProgress = min(1.0, max(0.0, effectiveDismissOffsetY / 420.0))
                let dismissScale = 1.0 - dismissProgress * 0.08
                let dismissCorner = min(36.0, effectiveDismissOffsetY * 0.25)

                TimelineView(.animation(paused: !needsFrameClock)) { timeline in
                    let now = timeline.date
                    let liveElapsed = model.currentElapsed(at: now)
                    let parallaxState = resolvedParallaxState(at: now, width: width)
                    let showHoldPauseChrome = model.isPaused
                        && parallaxState == nil
                        && activeGestureAxis == .undecided
                        && effectiveDismissOffsetY == 0

                    ZStack {
                        stageContent(
                            statistics: statistics,
                            width: width,
                            now: now,
                            liveElapsed: liveElapsed,
                            parallaxState: parallaxState
                        )
                        .contentShape(Rectangle())
                        .gesture(spatialTapGesture(width: width))
                        #if canImport(UIKit)
                        .gesture(
                            CareerStoryHoldGesture(
                                onHoldChanged: { isHolding in
                                    isHoldGestureActive = isHolding
                                }
                            )
                        )
                        .gesture(
                            CareerStoryPanGesture(
                                isEnabled: true,
                                shouldUseSystemZoomDismiss: shouldUseSystemZoomDismiss,
                                onChanged: { translation in
                                    handleStoryPanChanged(translation: translation, width: width)
                                },
                                onEnded: { translation, velocity, cancelled in
                                    handleStoryPanEnded(
                                        translation: translation,
                                        velocity: velocity,
                                        width: width,
                                        cancelled: cancelled
                                    )
                                }
                            )
                        )
                        #else
                        .simultaneousGesture(longPressHoldGesture)
                        #endif

                        // 无障碍超大字号时在底部浮出完整摘要条，确保可读且不裁切
                        if dynamicTypeSize.isAccessibilitySize {
                            accessibilitySummaryOverlay(statistics: statistics)
                        }

                        // 顶部进度条与工具栏（长按暂停时 0.25s 淡隐）
                        topChromeOverlay(
                            topSafe: topSafe,
                            liveElapsed: liveElapsed,
                            parallaxState: parallaxState
                        )
                        .opacity(showHoldPauseChrome ? 0 : 1)
                        .animation(.easeOut(duration: 0.25), value: showHoldPauseChrome)

                        // 暂停中央标志
                        if showHoldPauseChrome {
                            Circle()
                                .fill(CareerStoryTheme.pauseBadgeFill)
                                .frame(width: 56, height: 56)
                                .overlay {
                                    Image(systemName: "pause.fill")
                                        .font(CareerStoryTheme.Fonts.personaActionIcon)
                                        .foregroundStyle(CareerStoryTheme.pauseBadgeIcon)
                                }
                                .allowsHitTesting(false)
                                .transition(.opacity)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: dismissCorner, style: .continuous))
                .scaleEffect(dismissScale)
                .offset(y: effectiveDismissOffsetY)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(currentAccessibilitySummary(statistics: statistics))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment:
                        triggerStep(delta: 1)
                    case .decrement:
                        triggerStep(delta: -1)
                    @unknown default:
                        break
                    }
                }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - 预热三槽舞台与平面视差动力学

    private func resolvedParallaxState(at now: Date, width: CGFloat) -> ResolvedParallaxState? {
        guard let trans = parallaxTransition else { return nil }
        let progress: Double
        let animElapsed: Double
        if trans.isInteractive {
            progress = trans.startProgress
            animElapsed = 0
        } else {
            let start = trans.animationStartDate ?? now
            animElapsed = max(0, now.timeIntervalSince(start))
            let tNorm = min(1.0, animElapsed / max(0.08, trans.targetDuration))
            let eased = StoryCubicBezier.easeOutSmooth.value(at: tNorm)
            let endTarget = trans.isCancelling ? 0.0 : 1.0
            progress = StoryMotionMath.lerp(trans.startProgress, endTarget, eased)
        }
        let kinematics = CareerStoryParallaxMath.resolve(
            direction: trans.direction,
            progress: progress,
            width: width,
            reducedMotion: reduceMotion,
            isInteractive: trans.isInteractive,
            isCancelling: trans.isCancelling,
            commitBaseElapsed: trans.commitBaseElapsed,
            animElapsed: animElapsed
        )
        return ResolvedParallaxState(
            fromIndex: trans.fromIndex,
            toIndex: trans.toIndex,
            direction: trans.direction,
            outgoingFrozenElapsed: trans.outgoingFrozenElapsed,
            isInteractive: trans.isInteractive,
            isCancelling: trans.isCancelling,
            kinematics: kinematics
        )
    }

    private func resolvedDeckSlots(
        chapters: [CareerStoryChapterID],
        parallaxState: ResolvedParallaxState?
    ) -> [DeckSlot] {
        var indices = CareerStoryParallaxMath.deckIndices(
            around: model.currentIndex,
            chapterCount: chapters.count
        )
        if let state = parallaxState {
            for extra in [state.fromIndex, state.toIndex]
            where chapters.indices.contains(extra) && !indices.contains(extra) {
                indices.append(extra)
            }
            indices.sort()
        }
        let domainRaw = model.selectedDomain.rawValue
        let ringYear = model.selectedRingYear ?? 0
        return indices.map { idx in
            let chapter = chapters[idx]
            return DeckSlot(
                id: "\(domainRaw):\(chapter.rawValue):\(ringYear)",
                index: idx,
                chapter: chapter
            )
        }
    }

    private func slotPresentation(
        for slotIndex: Int,
        liveElapsed: Double,
        parallaxState: ResolvedParallaxState?
    ) -> SlotPresentation {
        if let state = parallaxState {
            if slotIndex == state.fromIndex {
                return SlotPresentation(
                    phaseOverride: .paused,
                    elapsedOverride: state.outgoingFrozenElapsed,
                    offsetX: state.kinematics.outgoingOffsetX,
                    backdropVeilOpacity: state.kinematics.outgoingBackdropVeilOpacity,
                    opacity: state.kinematics.outgoingOpacity,
                    zIndex: 1,
                    allowsHitTesting: false,
                    accessibilityHidden: true
                )
            }
            if slotIndex == state.toIndex {
                let incomingPhase: CareerStoryPhase = (state.isInteractive || state.isCancelling)
                    ? .idle
                    : .entering
                return SlotPresentation(
                    phaseOverride: incomingPhase,
                    elapsedOverride: state.kinematics.incomingElapsedOverride,
                    offsetX: state.kinematics.incomingOffsetX,
                    backdropVeilOpacity: 0,
                    opacity: state.kinematics.incomingOpacity,
                    zIndex: 2,
                    allowsHitTesting: false,
                    accessibilityHidden: true
                )
            }
            return SlotPresentation(
                phaseOverride: .idle,
                elapsedOverride: CareerStoryParallaxMath.idleNeighborPreviewElapsed,
                offsetX: 0,
                backdropVeilOpacity: 0,
                opacity: 0,
                zIndex: 0,
                allowsHitTesting: false,
                accessibilityHidden: true
            )
        }

        if slotIndex == model.currentIndex {
            return SlotPresentation(
                phaseOverride: nil,
                elapsedOverride: liveElapsed,
                offsetX: 0,
                backdropVeilOpacity: 0,
                opacity: 1,
                zIndex: 1,
                allowsHitTesting: dismissOffsetY == 0,
                accessibilityHidden: false
            )
        }

        return SlotPresentation(
            phaseOverride: .idle,
            elapsedOverride: CareerStoryParallaxMath.idleNeighborPreviewElapsed,
            offsetX: 0,
            backdropVeilOpacity: 0,
            opacity: 0,
            zIndex: 0,
            allowsHitTesting: false,
            accessibilityHidden: true
        )
    }

    private func stageContent(
        statistics: CareerStatistics,
        width: CGFloat,
        now: Date,
        liveElapsed: Double,
        parallaxState: ResolvedParallaxState?
    ) -> some View {
        let chapters = model.availableChapters
        let slots = resolvedDeckSlots(chapters: chapters, parallaxState: parallaxState)

        return ZStack {
            ForEach(slots) { slot in
                let presentation = slotPresentation(
                    for: slot.index,
                    liveElapsed: liveElapsed,
                    parallaxState: parallaxState
                )
                let context = model.makeChapterContext(
                    for: slot.index,
                    statistics: statistics,
                    at: now,
                    phaseOverride: presentation.phaseOverride,
                    elapsedOverride: presentation.elapsedOverride,
                    reduceMotion: reduceMotion
                )

                CareerStoryChapter(chapter: slot.chapter, context: context)
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .overlay {
                        CareerStoryTheme.stageBackdrop
                            .opacity(presentation.backdropVeilOpacity)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    .offset(x: presentation.offsetX)
                    .opacity(presentation.opacity)
                    .zIndex(presentation.zIndex)
                    .allowsHitTesting(presentation.allowsHitTesting)
                    .accessibilityHidden(presentation.accessibilityHidden)
            }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .clipped()
    }

    // MARK: - 顶部进度条与液态玻璃工具栏

    private func resolvedChromeChapter(parallaxState: ResolvedParallaxState?) -> CareerStoryChapterID {
        if let state = parallaxState,
           state.kinematics.clampedProgress > 0.5,
           model.availableChapters.indices.contains(state.toIndex) {
            return model.availableChapters[state.toIndex]
        }
        return model.currentChapter ?? .opening
    }

    private func topChromeOverlay(
        topSafe: CGFloat,
        liveElapsed: Double,
        parallaxState: ResolvedParallaxState?
    ) -> some View {
        let chapters = model.availableChapters
        let chapter = resolvedChromeChapter(parallaxState: parallaxState)
        let isDaytime = model.isDaytimeWatchHours(for: chapter)
        let chromeColor = CareerStoryTheme.chromeColor(for: chapter, isDaytimeWatchHours: isDaytime)
        let chromeScheme = CareerStoryTheme.statusBarScheme(for: chapter, isDaytimeWatchHours: isDaytime)
        let titleText = CareerStoryPresentation.chapterTitle(for: chapter, domain: model.selectedDomain)

        return VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Array(chapters.enumerated()), id: \.element) { idx, item in
                    let fillFraction = progressFillFraction(
                        for: idx,
                        chapter: item,
                        liveElapsed: liveElapsed,
                        parallaxState: parallaxState
                    )
                    GeometryReader { barProxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(chromeColor.opacity(0.28))
                            if fillFraction > 0 {
                                Capsule()
                                    .fill(chromeColor)
                                    .frame(width: barProxy.size.width * CGFloat(fillFraction))
                            }
                        }
                    }
                    .frame(height: 3)
                }
            }
            .padding(.horizontal, 12)

            HStack(spacing: 12) {
                Text(titleText)
                    .font(CareerStoryTheme.Fonts.chromeLabel)
                    .foregroundStyle(chromeColor.opacity(0.8))
                    .lineLimit(1)

                Spacer(minLength: 8)

                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 2) {
                        chromeGlassButton(
                            systemImage: "square.and.arrow.up",
                            accessibilityLabel: "分享生涯卡片",
                            chromeColor: chromeColor,
                            isBusy: model.isPreparingShare,
                            action: { model.prepareShareCard() }
                        )

                        chromeGlassButton(
                            systemImage: "xmark",
                            accessibilityLabel: "关闭生涯回顾",
                            chromeColor: chromeColor,
                            isBusy: false,
                            action: onClose
                        )
                    }
                }
                .environment(\.colorScheme, chromeScheme)
            }
            .frame(height: 44)
            .padding(.leading, 16)
            .padding(.trailing, 11)
        }
        .padding(.top, max(topSafe, 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeInOut(duration: 0.4), value: chapter)
        .animation(.easeInOut(duration: 0.4), value: isDaytime)
    }

    private func chromeGlassButton(
        systemImage: String,
        accessibilityLabel: String,
        chromeColor: Color,
        isBusy: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(chromeColor)
                } else {
                    Image(systemName: systemImage)
                        .font(CareerStoryTheme.Fonts.chromeIcon)
                        .foregroundStyle(chromeColor)
                }
            }
            .frame(width: 34, height: 34)
            .glassEffect(.regular.interactive(), in: .circle)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(accessibilityLabel)
    }

    private func progressFillFraction(
        for index: Int,
        chapter: CareerStoryChapterID,
        liveElapsed: Double,
        parallaxState: ResolvedParallaxState?
    ) -> Double {
        if index < model.currentIndex { return 1.0 }
        if index > model.currentIndex { return 0.0 }
        guard let dwell = CareerStoryPresentation.dwellSeconds(for: chapter), dwell > 0 else {
            return 1.0
        }
        if reduceMotion || voiceOverEnabled || dynamicTypeSize.isAccessibilitySize {
            return 1.0
        }
        let effectiveElapsed = parallaxState?.outgoingFrozenElapsed ?? liveElapsed
        return min(max(effectiveElapsed / dwell, 0.0), 1.0)
    }

    // MARK: - 解耦三手势与可取消转场收尾

    private func spatialTapGesture(width: CGFloat) -> some Gesture {
        SpatialTapGesture(coordinateSpace: .local)
            .onEnded { value in
                guard !isHoldGestureActive,
                      activeGestureAxis == .undecided,
                      Date().timeIntervalSince(lastHoldEndedAt) > 0.18 else {
                    return
                }
                if let trans = parallaxTransition {
                    guard !trans.isInteractive else { return }
                    settleActiveParallaxTransition(at: Date())
                }
                if value.location.x < width * 0.30 {
                    if model.currentIndex > 0 {
                        triggerStep(delta: -1)
                    } else {
                        model.replayCurrentChapter(reduceMotion: reduceMotion)
                    }
                } else {
                    triggerStep(delta: 1)
                }
            }
    }

    #if !canImport(UIKit)
    private var longPressHoldGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.22)
            .onChanged { _ in }
            .onEnded { _ in }
    }
    #endif

    private func handleStoryPanChanged(translation: CGPoint, width: CGFloat) {
        if isHoldGestureActive {
            isHoldGestureActive = false
        }
        let dx = translation.x
        let dy = translation.y
        let now = Date()

        if activeGestureAxis == .undecided {
            if abs(dy) > abs(dx), dy > 0, !shouldUseSystemZoomDismiss {
                interruptInFlightTransitionForGesture(at: now, width: width)
                activeGestureAxis = .verticalDismiss
                model.setVerticalDismissDragging(true, at: now)
                model.setPaused(true, at: now)
            } else if abs(dx) > abs(dy) * 1.25 {
                interruptInFlightTransitionForGesture(at: now, width: width)
                activeGestureAxis = .horizontalParallax
                model.setPaused(true, at: now)
                model.setTransitionActive(true, at: now)
            }
        }

        switch activeGestureAxis {
        case .verticalDismiss:
            if shouldUseSystemZoomDismiss {
                dismissOffsetY = 0
            } else {
                dismissOffsetY = max(0, dy)
            }

        case .horizontalParallax:
            guard !reduceMotion else { return }
            let dir = dx < 0 ? 1 : -1
            let target = model.currentIndex + dir
            let chapters = model.availableChapters
            guard chapters.indices.contains(target) else {
                parallaxTransition = nil
                return
            }
            let rawProgress = min(1.0, max(0.0, abs(Double(dx)) / Double(width)))
            let frozenElapsed = parallaxTransition?.outgoingFrozenElapsed ?? model.currentElapsed(at: now)
            parallaxTransition = ParallaxTransition(
                fromIndex: model.currentIndex,
                toIndex: target,
                direction: dir,
                startProgress: rawProgress,
                outgoingFrozenElapsed: frozenElapsed,
                commitBaseElapsed: CareerStoryParallaxMath.idleNeighborPreviewElapsed * rawProgress,
                animationStartDate: nil,
                isInteractive: true,
                isCancelling: false,
                targetDuration: CareerStoryParallaxMath.tapDuration
            )

        case .undecided:
            break
        }
    }

    private func handleStoryPanEnded(
        translation: CGPoint,
        velocity: CGPoint,
        width: CGFloat,
        cancelled: Bool
    ) {
        let dx = translation.x
        let dy = translation.y
        let vx = velocity.x
        let vy = velocity.y
        let axis = activeGestureAxis
        let now = Date()
        activeGestureAxis = .undecided

        if cancelled {
            cancelTransitionSettleTask()
            if dismissOffsetY > 0 {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                    dismissOffsetY = 0
                }
            }
            if let trans = parallaxTransition, trans.isInteractive {
                parallaxTransition = nil
            }
            model.setVerticalDismissDragging(false, at: now)
            model.setTransitionActive(false, at: now)
            if axis != .undecided {
                model.setPaused(false, at: now)
            }
            return
        }

        switch axis {
        case .verticalDismiss:
            model.setVerticalDismissDragging(false, at: now)
            if shouldUseSystemZoomDismiss {
                dismissOffsetY = 0
                model.setPaused(false, at: now)
            } else if dy > 120 || vy > 800 {
                onClose()
            } else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                    dismissOffsetY = 0
                }
                model.setPaused(false, at: now)
            }

        case .horizontalParallax:
            let dir = dx < 0 ? 1 : -1
            let target = model.currentIndex + dir
            let chapters = model.availableChapters
            let shouldCommit = CareerStoryParallaxMath.shouldCommitDrag(
                dx: dx,
                velocityX: vx,
                width: width,
                hasTargetChapter: chapters.indices.contains(target)
            )

            if reduceMotion {
                model.setTransitionActive(false, at: now)
                if shouldCommit {
                    commitCrossfade(to: target)
                } else {
                    model.setPaused(false, at: now)
                }
                return
            }

            if shouldCommit, var trans = parallaxTransition, trans.direction == dir {
                let duration = CareerStoryParallaxMath.releaseCommitDuration(fromProgress: trans.startProgress)
                trans.commitBaseElapsed = CareerStoryParallaxMath.idleNeighborPreviewElapsed * trans.startProgress
                trans.animationStartDate = now
                trans.isInteractive = false
                trans.isCancelling = false
                trans.targetDuration = duration
                parallaxTransition = trans
                scheduleTransitionSettle(after: duration)
            } else if var trans = parallaxTransition {
                let duration = CareerStoryParallaxMath.releaseCancelDuration(fromProgress: trans.startProgress)
                trans.animationStartDate = now
                trans.isInteractive = false
                trans.isCancelling = true
                trans.targetDuration = duration
                parallaxTransition = trans
                scheduleTransitionSettle(after: duration)
            } else {
                model.setTransitionActive(false, at: now)
                model.setPaused(false, at: now)
            }

        case .undecided:
            break
        }
    }

    private func triggerStep(delta: Int) {
        if let existing = parallaxTransition, !existing.isInteractive {
            settleActiveParallaxTransition(at: Date())
        }
        let target = model.currentIndex + delta
        let chapters = model.availableChapters
        guard chapters.indices.contains(target) else { return }

        if reduceMotion {
            commitCrossfade(to: target)
        } else {
            let now = Date()
            let frozenElapsed = model.currentElapsed(at: now)
            let duration = CareerStoryParallaxMath.tapDuration
            model.setTransitionActive(true, at: now)
            parallaxTransition = ParallaxTransition(
                fromIndex: model.currentIndex,
                toIndex: target,
                direction: delta >= 0 ? 1 : -1,
                startProgress: 0,
                outgoingFrozenElapsed: frozenElapsed,
                commitBaseElapsed: CareerStoryParallaxMath.idleNeighborPreviewElapsed,
                animationStartDate: now,
                isInteractive: false,
                isCancelling: false,
                targetDuration: duration
            )
            scheduleTransitionSettle(after: duration)
        }
    }

    private func commitCrossfade(to target: Int) {
        cancelTransitionSettleTask()
        parallaxTransition = nil
        withAnimation(.easeInOut(duration: CareerStoryParallaxMath.crossfadeDuration)) {
            model.commitChapterIndex(target, initialElapsed: 60.0, reduceMotion: true)
        }
    }

    private func interruptInFlightTransitionForGesture(at now: Date, width: CGFloat) {
        cancelTransitionSettleTask()
        guard let existing = parallaxTransition, !existing.isInteractive else { return }
        let currentState = resolvedParallaxState(at: now, width: width)
        let currentProgress = currentState?.kinematics.clampedProgress ?? existing.startProgress
        parallaxTransition = nil
        if !existing.isCancelling, currentProgress >= 0.5 {
            let animElapsed = existing.animationStartDate.map { max(0, now.timeIntervalSince($0)) } ?? existing.targetDuration
            let settledElapsed = existing.commitBaseElapsed + animElapsed
            model.commitChapterIndex(
                existing.toIndex,
                initialElapsed: settledElapsed,
                reduceMotion: reduceMotion
            )
        } else {
            model.setTransitionActive(false, at: now)
        }
    }

    private func scheduleTransitionSettle(after duration: Double) {
        cancelTransitionSettleTask()
        let expectedGen = transitionGeneration
        transitionSettleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0.01, duration)))
            guard !Task.isCancelled, expectedGen == transitionGeneration else { return }
            settleActiveParallaxTransition(at: Date())
        }
    }

    private func cancelTransitionSettleTask() {
        transitionGeneration &+= 1
        transitionSettleTask?.cancel()
        transitionSettleTask = nil
    }

    private func settleActiveParallaxTransition(at now: Date) {
        cancelTransitionSettleTask()
        guard let trans = parallaxTransition else { return }
        parallaxTransition = nil

        if trans.isCancelling {
            model.setTransitionActive(false, at: now)
            model.setPaused(false, at: now)
        } else {
            let animElapsed = trans.animationStartDate.map {
                max(trans.targetDuration, now.timeIntervalSince($0))
            } ?? trans.targetDuration
            let settledElapsed = trans.commitBaseElapsed + animElapsed
            model.commitChapterIndex(
                trans.toIndex,
                initialElapsed: settledElapsed,
                reduceMotion: reduceMotion
            )
        }
    }

    private func resetTransientInteractionState() {
        cancelTransitionSettleTask()
        isHoldGestureActive = false
        parallaxTransition = nil
        dismissOffsetY = 0
        activeGestureAxis = .undecided
    }

    // MARK: - 无障碍与状态兜底页

    private func currentAccessibilitySummary(statistics: CareerStatistics) -> String {
        guard let chapter = model.currentChapter else { return "我的生涯" }
        return CareerStoryPresentation.accessibilitySummary(
            for: chapter,
            domain: model.selectedDomain,
            statistics: statistics,
            displayName: model.effectiveDisplayName,
            isSelf: model.isSelf,
            publicRatings: model.publicRatings,
            selectedRingYear: model.selectedRingYear
        )
    }

    private func accessibilitySummaryOverlay(statistics: CareerStatistics) -> some View {
        VStack {
            Spacer()
            ScrollView {
                Text(currentAccessibilitySummary(statistics: statistics))
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .frame(maxHeight: 150)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private var loadingStage: some View {
        ZStack {
            CareerStoryTheme.Opening.background
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .tint(CareerStoryTheme.Opening.ink)
                    .controlSize(.large)
                Text("正在整理生涯回顾")
                    .font(CareerStoryTheme.Fonts.openingSub)
                    .foregroundStyle(CareerStoryTheme.Opening.secondary)
            }

            standaloneCloseButton(forceDarkScheme: true)
        }
    }

    private func failedStage(failure: Failure) -> some View {
        ZStack {
            ChogumiColors.canvas
                .ignoresSafeArea()

            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.retry(reduceMotion: reduceMotion) }
                )
            }

            standaloneCloseButton(forceDarkScheme: false)
        }
    }

    private var emptyStage: some View {
        ZStack {
            ChogumiColors.canvas
                .ignoresSafeArea()

            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: PageState<Never>.empty(
                        PageStateCopy(
                            title: "还没有收藏记录",
                            message: "标记几部看过的作品后，就能生成专属的番组生涯回顾。"
                        )
                    )
                )
            }

            standaloneCloseButton(forceDarkScheme: false)
        }
    }

    @ViewBuilder
    private func standaloneCloseButton(forceDarkScheme: Bool) -> some View {
        let button = VStack {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(CareerStoryTheme.Fonts.chromeIcon)
                        .foregroundStyle(forceDarkScheme ? CareerStoryTheme.Opening.chrome : .primary)
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭生涯回顾")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Spacer()
        }

        if forceDarkScheme {
            button.environment(\.colorScheme, .dark)
        } else {
            button
        }
    }
}

private struct StoryStatusBarSchemeModifier: ViewModifier {
    let scheme: ColorScheme?

    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content
                .toolbarColorScheme(scheme, for: .statusBar)
                .preferredColorScheme(scheme)
        } else {
            content
                .preferredColorScheme(scheme)
        }
    }
}

#if canImport(UIKit)
/// 生涯故事播放器长按暂停手势桥接：
/// - `cancelsTouchesInView = false` 且允许与系统缩放下拉及横向翻页手势共存；
/// - 静止按住 0.22s 进入暂停，若此后继续滑动超过 18pt 则立即取消长按态并放行后续拖曳。
private struct CareerStoryHoldGesture: UIGestureRecognizerRepresentable {
    let onHoldChanged: @MainActor (Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.22
        recognizer.allowableMovement = 10
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let coordinateView = recognizer.view?.window ?? recognizer.view
        switch recognizer.state {
        case .began:
            context.coordinator.beganLocation = recognizer.location(in: coordinateView)
            onHoldChanged(true)
        case .changed:
            if let start = context.coordinator.beganLocation {
                let current = recognizer.location(in: coordinateView)
                if hypot(current.x - start.x, current.y - start.y) > 18 {
                    context.coordinator.beganLocation = nil
                    onHoldChanged(false)
                    recognizer.isEnabled = false
                    recognizer.isEnabled = true
                }
            }
        case .ended, .cancelled, .failed:
            context.coordinator.beganLocation = nil
            onHoldChanged(false)
        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var beganLocation: CGPoint?

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// 生涯故事播放器方向门控 UIKit 拖动手势桥接：
/// - 在原生 `.navigationTransition(.zoom)` 呈递路径下仅在横向翻页（`abs(dx) > abs(dy) * 1.25`）时启认，
///   纵向拖曳在 `gestureRecognizerShouldBegin` 阶段即主动失败，让系统原生的缩放下拉退场手势完整接管；
/// - 在无系统缩放的降级路径或减弱动态模式下同时放行向下拖曳，驱动兜底下滑退场。
private struct CareerStoryPanGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let shouldUseSystemZoomDismiss: Bool
    let onChanged: @MainActor (CGPoint) -> Void
    let onEnded: @MainActor (CGPoint, CGPoint, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            shouldUseSystemZoomDismiss: shouldUseSystemZoomDismiss
        )
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.shouldUseSystemZoomDismiss = shouldUseSystemZoomDismiss
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinateView = recognizer.view?.window ?? recognizer.view
        let translation = recognizer.translation(in: coordinateView)
        let velocity = recognizer.velocity(in: coordinateView)

        switch recognizer.state {
        case .began, .changed:
            onChanged(translation)
        case .ended:
            onEnded(translation, velocity, false)
        case .cancelled, .failed:
            onEnded(translation, velocity, true)
        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var shouldUseSystemZoomDismiss: Bool

        init(isEnabled: Bool, shouldUseSystemZoomDismiss: Bool) {
            self.isEnabled = isEnabled
            self.shouldUseSystemZoomDismiss = shouldUseSystemZoomDismiss
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                return false
            }
            let coordinateView = pan.view?.window ?? pan.view
            let velocity = pan.velocity(in: coordinateView)
            let translation = pan.translation(in: coordinateView)
            let hasVelocity = abs(velocity.x) > 1 || abs(velocity.y) > 1
            let absX = hasVelocity ? abs(velocity.x) : abs(translation.x)
            let absY = hasVelocity ? abs(velocity.y) : abs(translation.y)

            if absX > absY * 1.25 {
                return true
            }
            if !shouldUseSystemZoomDismiss {
                let signedY = hasVelocity ? velocity.y : translation.y
                return signedY > 0 && absY > absX
            }
            return false
        }
    }
}
#endif

#if DEBUG
#Preview("生涯播放器 完整外壳") {
    let container = AppContainer()
    let model = CareerStoryViewModel(
        previewStatistics: CareerStoryFixtures.statistics,
        domain: .all,
        isSelf: true,
        container: container
    )
    CareerStoryScreen(previewModel: model, container: container)
}
#endif
