import ChogumiModel
import ChogumiUI
import SwiftUI

/// 「每日放送」独立二级页面（高密度克制七日色谱版）：
/// - 顶栏：内联标题 `"每日放送"` + 右侧克制语义图标组（已登录时「只看我在追」与「单日 3 列海报墙 ↔ 七日多列表」切换）；
/// - 单日模式：顶部吸顶紧凑 7 日色条 + 共享 `ChogumiWheelPagerStage` 1:1 左右跟手切日（每星期独立保留滚动位置），
///   页内含单行克制星期抬头、单排紧凑「我在追」横轨与 3 列全幅暗幕海报墙；
/// - 七日多列表模式：收起顶部 7 日条最大化屏效，展示带 `3.5pt` 顶色条的七列并排排期墙，点列头直入单日；
/// - 状态机：完整接入 `PageState` / `PageStateScrollStage` / `PageStatusView`、`.scrollEdgeEffectStyle(.soft, for: .top)` 与下拉刷新。
struct CalendarScreen: View {
    let container: AppContainer
    let onOpenSubject: @MainActor (Int) -> Void
    let onOpenGlobalSearch: (@MainActor () -> Void)?

    @State private var viewModel: CalendarViewModel
    @State private var swipeController: ChogumiWheelSwipeController<Int>
    @State private var scrollStore: ChogumiWheelPagerScrollStore<Int>
    @State private var hasMountedWeekBoard: Bool
    @Environment(\.chogumiAppTime) private var envAppTime
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if DEBUG
    private let sessionOverride: SessionState?
    private let previewNowMillis: Int64?
    private let previewFeatures: AppFeatures?
    #endif

    init(
        container: AppContainer,
        onOpenSubject: @escaping @MainActor (Int) -> Void,
        onOpenGlobalSearch: (@MainActor () -> Void)? = nil
    ) {
        let initialWeekday = CalendarWeekdaySelection.clampedWeekday(
            airingNow(atMillis: container.appTime.nowMillis).weekday
        )
        let initialModel = CalendarViewModel(container: container)
        self.container = container
        self.onOpenSubject = onOpenSubject
        self.onOpenGlobalSearch = onOpenGlobalSearch
        self._viewModel = State(initialValue: initialModel)
        self._swipeController = State(initialValue: ChogumiWheelSwipeController(initialSelection: initialWeekday))
        self._scrollStore = State(initialValue: ChogumiWheelPagerScrollStore())
        self._hasMountedWeekBoard = State(initialValue: initialModel.displayMode == .weekBoard)
        #if DEBUG
        self.sessionOverride = nil
        self.previewNowMillis = nil
        self.previewFeatures = nil
        #endif
    }

    /// 供壳层导航注册表直接装配的便捷构造器（内部仍仅保留纯回调闭包，零页面间耦合）。
    init(container: AppContainer, router: AppRouter) {
        self.init(
            container: container,
            onOpenSubject: { subjectId in
                router.openSubject(id: subjectId)
            },
            onOpenGlobalSearch: {
                router.openSearch()
            }
        )
    }

    #if DEBUG
    init(
        previewModel: CalendarViewModel,
        container: AppContainer,
        sessionOverride: SessionState? = nil,
        previewNowMillis: Int64? = nil,
        previewFeatures: AppFeatures? = nil,
        previewScrollStore: ChogumiWheelPagerScrollStore<Int>? = nil,
        onOpenSubject: @escaping @MainActor (Int) -> Void = { _ in },
        onOpenGlobalSearch: (@MainActor () -> Void)? = {}
    ) {
        let nowMillis = previewNowMillis ?? container.appTime.nowMillis
        let initialWeekday = previewModel.effectiveSelectedWeekday(nowMillis: nowMillis)
        self.container = container
        self.onOpenSubject = onOpenSubject
        self.onOpenGlobalSearch = onOpenGlobalSearch
        self._viewModel = State(initialValue: previewModel)
        self._swipeController = State(initialValue: ChogumiWheelSwipeController(initialSelection: initialWeekday))
        self._scrollStore = State(initialValue: previewScrollStore ?? ChogumiWheelPagerScrollStore())
        self._hasMountedWeekBoard = State(initialValue: previewModel.displayMode == .weekBoard)
        self.sessionOverride = sessionOverride
        self.previewNowMillis = previewNowMillis
        self.previewFeatures = previewFeatures
    }
    #endif

    private var effectiveSessionState: SessionState {
        #if DEBUG
        sessionOverride ?? container.sessionState
        #else
        container.sessionState
        #endif
    }

    private var isAuthenticatedSession: Bool {
        if case .authenticated = effectiveSessionState {
            return true
        }
        return false
    }

    private var effectiveNowMillis: Int64 {
        #if DEBUG
        if let previewNowMillis {
            return previewNowMillis
        }
        #endif
        return (envAppTime ?? container.appTime).nowMillis
    }

    private var effectiveAiringDate: BangumiSite.CalendarDay {
        airingDate(atMillis: effectiveNowMillis)
    }

    private var resolvedFeatures: AppFeatures {
        #if DEBUG
        if let previewFeatures {
            return previewFeatures
        }
        #endif
        return container.resolvedFeatures
    }

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var modeSwitchAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    var body: some View {
        @Bindable var bindableViewModel = viewModel
        let nowMillis = effectiveNowMillis
        let selectedWeekday = viewModel.effectiveSelectedWeekday(nowMillis: nowMillis)
        let isWeekBoard = viewModel.displayMode == .weekBoard
        let isDayGrid = !isWeekBoard
        let dayStrip = CalendarPresentation.makeDayStrip(
            nowMillis: nowMillis,
            selectedWeekday: selectedWeekday
        )
        let pageState = viewModel.resolvePageState(
            sessionState: effectiveSessionState,
            nowMillis: nowMillis,
            showPublicRatings: resolvedFeatures.publicRatings,
            hasGlobalSearchAction: onOpenGlobalSearch != nil
        )

        ZStack {
            VStack(spacing: 0) {
                CalendarDayStripView(
                    days: dayStrip,
                    onSelectWeekday: selectWeekdayFromStrip(_:)
                )

                dayGridStageBody(
                    for: pageState,
                    selectedWeekday: selectedWeekday,
                    nowMillis: nowMillis,
                    isDayGrid: isDayGrid
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .allowsHitTesting(isDayGrid)
            .accessibilityHidden(!isDayGrid)

            if hasMountedWeekBoard {
                weekBoardStageBody(
                    for: pageState,
                    selectedWeekday: selectedWeekday,
                    nowMillis: nowMillis,
                    isWeekBoard: isWeekBoard
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .chogumiCanvasBackground()
                .opacity(isWeekBoard ? 1 : 0)
                .allowsHitTesting(isWeekBoard)
                .accessibilityHidden(!isWeekBoard)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                .zIndex(1)
            }
        }
        .animation(modeSwitchAnimation, value: isWeekBoard)
        .chogumiCanvasBackground()
        .sensoryFeedback(.selection, trigger: selectedWeekday)
        .sensoryFeedback(.selection, trigger: viewModel.displayMode)
        .navigationTitle(Text(verbatim: "每日放送"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isAuthenticatedSession {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let anim = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
                        withAnimation(anim) {
                            viewModel.toggleOnlyFollowing()
                        }
                    } label: {
                        ChogumiCollectionStatusIcon(
                            collectionType: .doing,
                            font: ChogumiTypography.actionSecondary,
                            fontWeight: .semibold,
                            imageScale: .small,
                            tint: viewModel.onlyFollowing
                                ? ChogumiCalendarColors.ink(for: selectedWeekday)
                                : ChogumiColors.inkSecondary
                        )
                    }
                    .accessibilityLabel(
                        Text(verbatim: viewModel.onlyFollowing ? "取消只看我在追" : "只看我在追")
                    )
                    .accessibilityAddTraits(viewModel.onlyFollowing ? .isSelected : [])
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    swipeController.cancelActiveGesture(syncingTo: selectedWeekday)
                    withAnimation(modeSwitchAnimation) {
                        hasMountedWeekBoard = true
                        viewModel.toggleDisplayMode()
                    }
                } label: {
                    Image(systemName: viewModel.displayMode.toggleTargetSymbolName)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .foregroundStyle(
                            viewModel.displayMode == .weekBoard
                                ? ChogumiCalendarColors.ink(for: selectedWeekday)
                                : ChogumiColors.inkPrimary
                        )
                }
                .accessibilityLabel(Text(verbatim: viewModel.displayMode.toggleAccessibilityLabel))
            }
        }
        .collectionEditSheet(
            target: $bindableViewModel.editTarget,
            container: container,
            onCommitted: {
                viewModel.reloadAfterCollectionSheet(nowMillis: effectiveNowMillis)
            }
        )
        .task {
            await viewModel.observeWhileVisible { [envAppTime, container] in
                #if DEBUG
                if let previewNowMillis {
                    return previewNowMillis
                }
                #endif
                return (envAppTime ?? container.appTime).nowMillis
            }
        }
        .onChange(of: viewModel.displayMode, initial: true) { _, nextMode in
            if nextMode == .weekBoard && !hasMountedWeekBoard {
                hasMountedWeekBoard = true
            }
        }
        .onChange(of: effectiveSessionState, initial: true) { previousState, nextState in
            if previousState != nextState {
                scrollStore.resetAll()
            }
            viewModel.syncSessionState(nextState, nowMillis: effectiveNowMillis)
            swipeController.syncExternalSelection(viewModel.effectiveSelectedWeekday(nowMillis: effectiveNowMillis))
        }
        .onChange(of: viewModel.onlyFollowing) { _, _ in
            scrollStore.resetAll()
        }
        .onChange(of: effectiveAiringDate) { _, _ in
            viewModel.handleAiringDateChanged(nowMillis: effectiveNowMillis)
        }
        .onChange(of: selectedWeekday) { _, nextDay in
            swipeController.syncExternalSelection(nextDay)
        }
    }

    @ViewBuilder
    private func dayGridStageBody(
        for pageState: PageState<CalendarDayPresentation>,
        selectedWeekday: Int,
        nowMillis: Int64,
        isDayGrid: Bool
    ) -> some View {
        if showsWeekContent(for: pageState) {
            dayGridPagerStage(
                selectedWeekday: selectedWeekday,
                nowMillis: nowMillis,
                isDayGrid: isDayGrid
            )
        } else {
            nonContentStage(
                for: pageState,
                selectedWeekday: selectedWeekday,
                nowMillis: nowMillis
            )
        }
    }

    @ViewBuilder
    private func weekBoardStageBody(
        for pageState: PageState<CalendarDayPresentation>,
        selectedWeekday: Int,
        nowMillis: Int64,
        isWeekBoard: Bool
    ) -> some View {
        if showsWeekContent(for: pageState) {
            weekBoardScrollStage(
                selectedWeekday: selectedWeekday,
                nowMillis: nowMillis,
                isWeekBoard: isWeekBoard
            )
        } else {
            nonContentStage(
                for: pageState,
                selectedWeekday: selectedWeekday,
                nowMillis: nowMillis
            )
        }
    }

    private func showsWeekContent(for pageState: PageState<CalendarDayPresentation>) -> Bool {
        switch pageState {
        case .content:
            return true
        case .empty:
            // 全周有数据、仅当前单日无排期时保持翻页舞台与七日表活跃，确保横滑切日与切视图不断链。
            return (viewModel.weekLoad.valueOrNil ?? [:]).values.contains {
                !$0.isEmpty || !$0.following.isEmpty
            }
        default:
            return false
        }
    }

    @ViewBuilder
    private func nonContentStage(
        for pageState: PageState<CalendarDayPresentation>,
        selectedWeekday: Int,
        nowMillis: Int64
    ) -> some View {
        switch pageState {
        case .initializing, .loading:
            ScrollView(.vertical) {
                CalendarSkeletonView()
            }
            .scrollEdgeEffectStyle(.soft, for: .top)

        case .content:
            EmptyView()

        case .unauthenticated:
            PageStateScrollStage(canvasColor: nil) {
                PageStatusView(
                    state: pageState,
                    onPrimaryAction: requestLogin
                )
            }

        case .offline:
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: refreshFromStage
            ) {
                PageStatusView(
                    state: pageState,
                    onPrimaryAction: {
                        viewModel.triggerReload(refresh: true, nowMillis: effectiveNowMillis)
                    }
                )
            }

        case .serverUnavailable(let reason):
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: refreshFromStage
            ) {
                PageStatusView(
                    state: pageState,
                    onPrimaryAction: {
                        if reason == .webSessionRequired {
                            container.requestLogin()
                        } else {
                            viewModel.triggerReload(refresh: true, nowMillis: effectiveNowMillis)
                        }
                    }
                )
            }

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: errorStageRefresh(for: effectiveSessionState)
            ) {
                PageStatusView(
                    state: pageState,
                    onPrimaryAction: {
                        handleFailureAction(failure: failure, sessionState: effectiveSessionState)
                    }
                )
            }

        case .empty(let copy):
            let todayWeekday = CalendarWeekdaySelection.clampedWeekday(airingNow(atMillis: nowMillis).weekday)
            emptyStageView(copy: copy, selectedWeekday: selectedWeekday, todayWeekday: todayWeekday)

        case .placeholder:
            PageStateScrollStage(canvasColor: nil) {
                PageStatusView(state: pageState)
            }
        }
    }

    private func dayGridPagerStage(
        selectedWeekday: Int,
        nowMillis: Int64,
        isDayGrid: Bool
    ) -> some View {
        ChogumiWheelPagerStage(
            items: CalendarWeekdaySelection.weekdays,
            currentItem: selectedWeekday,
            controller: swipeController,
            wrapsAround: true,
            isSwipeEnabled: isDayGrid,
            drawsCanvasBackground: false,
            onCommitSelection: { nextWeekday in
                viewModel.selectWeekday(nextWeekday)
            }
        ) { weekday in
            let dayPresentation = viewModel.dayPresentation(
                for: weekday,
                nowMillis: nowMillis,
                showPublicRatings: resolvedFeatures.publicRatings
            )
            CalendarDayPagerSlotView(
                weekday: weekday,
                presentation: dayPresentation,
                todayWeekday: CalendarWeekdaySelection.clampedWeekday(airingNow(atMillis: nowMillis).weekday),
                onlyFollowing: viewModel.onlyFollowing,
                scrollStore: scrollStore,
                coverQuality: coverQuality,
                features: resolvedFeatures,
                markOrigin: viewModel.markOrigin,
                container: container,
                collectionTypeProvider: { subjectId, fallback in
                    viewModel.resolvedCollectionType(for: subjectId, fallback: fallback)
                },
                hasPendingMarkProvider: { subjectId in
                    viewModel.hasPendingMark(for: subjectId)
                },
                onOpenSubject: onOpenSubject,
                onEditSubject: viewModel.openCollectionSheet(for:),
                onJumpToToday: { today in
                    selectWeekdayFromStrip(today)
                },
                onClearOnlyFollowing: {
                    viewModel.clearOnlyFollowing()
                },
                onRefresh: refreshFromStage
            )
        }
    }

    private func weekBoardScrollStage(
        selectedWeekday: Int,
        nowMillis: Int64,
        isWeekBoard: Bool
    ) -> some View {
        let columns = viewModel.weekBoardColumns(
            nowMillis: nowMillis,
            showPublicRatings: resolvedFeatures.publicRatings
        )

        return ScrollView(.vertical) {
            CalendarWeekBoardView(
                columns: columns,
                selectedWeekday: selectedWeekday,
                isVisible: isWeekBoard,
                onlyFollowing: viewModel.onlyFollowing,
                coverQuality: coverQuality,
                features: resolvedFeatures,
                markOrigin: viewModel.markOrigin,
                container: container,
                collectionTypeProvider: { subjectId, fallback in
                    viewModel.resolvedCollectionType(for: subjectId, fallback: fallback)
                },
                hasPendingMarkProvider: { subjectId in
                    viewModel.hasPendingMark(for: subjectId)
                },
                onSelectWeekday: { weekday in
                    swipeController.cancelActiveGesture(syncingTo: weekday)
                    withAnimation(modeSwitchAnimation) {
                        viewModel.diveIntoWeekdayFromBoard(weekday)
                    }
                },
                onOpenSubject: onOpenSubject,
                onEditSubject: viewModel.openCollectionSheet(for:),
                onClearOnlyFollowing: {
                    viewModel.clearOnlyFollowing()
                }
            )
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .refreshable {
            await viewModel.refresh(nowMillis: effectiveNowMillis)
        }
    }

    private func emptyStageView(
        copy: PageStateCopy?,
        selectedWeekday: Int,
        todayWeekday: Int
    ) -> some View {
        PageStateScrollStage(
            canvasColor: nil,
            onRefresh: refreshFromStage
        ) {
            PageStatusView(
                state: PageState<Never>.empty(copy),
                onPrimaryAction: resolveEmptyAction(
                    copy: copy,
                    selectedWeekday: selectedWeekday,
                    todayWeekday: todayWeekday
                )
            )
        }
    }

    // MARK: - 动作辅助

    private func selectWeekdayFromStrip(_ weekday: Int) {
        let currentWeekday = viewModel.effectiveSelectedWeekday(nowMillis: effectiveNowMillis)
        swipeController.cancelActiveGesture(syncingTo: weekday)
        if weekday == currentWeekday {
            scrollStore.scrollToTop(for: weekday, animated: true)
        } else {
            viewModel.selectWeekday(weekday)
        }
    }

    private func requestLogin() {
        container.requestLogin()
    }

    private func errorStageRefresh(for sessionState: SessionState) -> (@Sendable () async -> Void)? {
        if case .initializationError = sessionState {
            return nil
        }
        return refreshFromStage
    }

    private func handleFailureAction(failure: Failure, sessionState: SessionState) {
        if case .initializationError = sessionState {
            Task {
                await container.retrySessionInitialization()
            }
            return
        }
        if failure == .rejected(.webLoginRequired) || failure == .notLoggedIn {
            container.requestLogin()
        } else {
            viewModel.triggerReload(refresh: true, nowMillis: effectiveNowMillis)
        }
    }

    private func resolveEmptyAction(
        copy: PageStateCopy?,
        selectedWeekday: Int,
        todayWeekday: Int
    ) -> (@MainActor () -> Void)? {
        guard let actionTitle = copy?.primaryActionTitle else { return nil }
        if actionTitle == "回到今天", selectedWeekday != todayWeekday {
            return {
                selectWeekdayFromStrip(todayWeekday)
            }
        }
        return onOpenGlobalSearch
    }

    private var refreshFromStage: @Sendable () async -> Void {
        let model = viewModel
        let containerRef = container
        let envTime = envAppTime
        return { @MainActor in
            let nowMillis = (envTime ?? containerRef.appTime).nowMillis
            await model.refresh(nowMillis: nowMillis)
        }
    }
}

// MARK: - 单星期独立滚动槽（保持各星期独立滚动状态）

private struct CalendarDayPagerSlotView: View {
    let weekday: Int
    let presentation: CalendarDayPresentation
    let todayWeekday: Int
    let onlyFollowing: Bool
    let scrollStore: ChogumiWheelPagerScrollStore<Int>
    let coverQuality: CoverQuality
    let features: AppFeatures
    let markOrigin: MarkOrigin
    let container: AppContainer
    let collectionTypeProvider: (Int, CollectionType?) -> CollectionType?
    let hasPendingMarkProvider: (Int) -> Bool
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void
    let onJumpToToday: @MainActor (Int) -> Void
    let onClearOnlyFollowing: @MainActor () -> Void
    let onRefresh: @Sendable () async -> Void

    var body: some View {
        if presentation.isEmpty {
            let copy = CalendarPresentation.emptyDayCopy(weekday: weekday, todayWeekday: todayWeekday)
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: onRefresh
            ) {
                PageStatusView(
                    state: PageState<Never>.empty(copy),
                    onPrimaryAction: weekday != todayWeekday
                        ? { @MainActor in onJumpToToday(todayWeekday) }
                        : nil
                )
            }
        } else {
            ScrollView(.vertical) {
                CalendarSectionsView(
                    presentation: presentation,
                    onlyFollowing: onlyFollowing,
                    coverQuality: coverQuality,
                    features: features,
                    markOrigin: markOrigin,
                    container: container,
                    collectionTypeProvider: collectionTypeProvider,
                    hasPendingMarkProvider: hasPendingMarkProvider,
                    onOpenSubject: onOpenSubject,
                    onEditSubject: onEditSubject,
                    onClearOnlyFollowing: onClearOnlyFollowing
                )
            }
            .chogumiWheelPagerScrollPosition(store: scrollStore, item: weekday)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .refreshable {
                await onRefresh()
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
@MainActor
private enum CalendarPreviewFixtures {
    static let signedInAccount = SignedInAccount(userId: 800001, username: "chogumi")

    /// 2026-11-26（周四）北京时间 21:40。
    static var thursdayNightMillis: Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.bangumiTimeZone
        let date = calendar.date(
            from: DateComponents(year: 2026, month: 11, day: 26, hour: 21, minute: 40)
        )!
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    static func makeSampleSubject(id: Int, name: String, score: Double, eps: Int = 12) -> SubjectBo {
        SubjectBo(
            id: id,
            type: .anime,
            name: name,
            nameCn: name,
            ratingScore: score,
            eps: eps
        )
    }

    static func makeLiveWeekModel(
        container: AppContainer,
        displayMode: CalendarDisplayMode = .dayGrid
    ) -> CalendarViewModel {
        let s1 = makeSampleSubject(id: 490101, name: "大理寺日志 第三季", score: 8.3)
        let s2 = makeSampleSubject(id: 490102, name: "药屋少女的呢喃 第二季", score: 8.7, eps: 24)
        let s3 = makeSampleSubject(id: 490103, name: "蓝箱", score: 8.2, eps: 25)
        let s4 = makeSampleSubject(id: 425998, name: "葬送的芙莉莲 第二季", score: 9.1, eps: 28)
        let s5 = makeSampleSubject(id: 490105, name: "迷宫饭 特别放送", score: 8.9)
        let s6 = makeSampleSubject(id: 490106, name: "学生会也有洞！", score: 7.8)
        let s7 = makeSampleSubject(id: 490107, name: "胆大党 第二季", score: 8.4)
        let s8 = makeSampleSubject(id: 490108, name: "青春猪头少年 圣诞篇", score: 8.5)
        let s9 = makeSampleSubject(id: 490109, name: "深夜重拳 特别篇", score: 7.9, eps: 6)

        let thursday = CalendarDaySections(
            following: [
                CalendarEntry(item: CalendarItemBo(subject: s2, watchers: 26300), airing: AiringMinute(minutes: 19 * 60 + 30)),
                CalendarEntry(item: CalendarItemBo(subject: s4, watchers: 48200), airing: AiringMinute(minutes: 22 * 60)),
                CalendarEntry(item: CalendarItemBo(subject: s6, watchers: 11250), airing: AiringMinute(minutes: 22 * 60 + 30)),
            ],
            slots: [
                AiringSlot(minute: AiringMinute(minutes: 12 * 60), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: s1, watchers: 9840), airing: AiringMinute(minutes: 12 * 60)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 19 * 60 + 30), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: s2, watchers: 26300), airing: AiringMinute(minutes: 19 * 60 + 30)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 20 * 60 + 30), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: s3, watchers: 14890), airing: AiringMinute(minutes: 20 * 60 + 30)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 22 * 60), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: s4, watchers: 48200), airing: AiringMinute(minutes: 22 * 60)),
                    CalendarEntry(item: CalendarItemBo(subject: s5, watchers: 32100), airing: AiringMinute(minutes: 22 * 60)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 22 * 60 + 30), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: s6, watchers: 11250), airing: AiringMinute(minutes: 22 * 60 + 30)),
                    CalendarEntry(item: CalendarItemBo(subject: s7, watchers: 22190), airing: AiringMinute(minutes: 22 * 60 + 30)),
                    CalendarEntry(item: CalendarItemBo(subject: s8, watchers: 19400), airing: AiringMinute(minutes: 22 * 60 + 30)),
                ]),
            ],
            unknown: [
                CalendarEntry(item: CalendarItemBo(subject: s9, watchers: 5320), airing: nil),
            ]
        )

        var week: [Int: CalendarDaySections] = [4: thursday]
        for day in CalendarWeekdaySelection.weekdays where day != 4 {
            let a = makeSampleSubject(id: 500000 + day * 10 + 1, name: "周\(CalendarPresentation.weekdayShortKanji(day))主打番剧 A", score: 8.2)
            let b = makeSampleSubject(id: 500000 + day * 10 + 2, name: "周\(CalendarPresentation.weekdayShortKanji(day))深夜新作 B", score: 7.9)
            let c = makeSampleSubject(id: 500000 + day * 10 + 3, name: "周\(CalendarPresentation.weekdayShortKanji(day))续作番 C", score: 8.5)
            week[day] = CalendarDaySections(
                following: [],
                slots: [
                    AiringSlot(minute: AiringMinute(minutes: 22 * 60), entries: [
                        CalendarEntry(item: CalendarItemBo(subject: a, watchers: 8400), airing: AiringMinute(minutes: 22 * 60)),
                        CalendarEntry(item: CalendarItemBo(subject: b, watchers: 5200), airing: AiringMinute(minutes: 22 * 60)),
                    ]),
                    AiringSlot(minute: AiringMinute(minutes: 23 * 60 + 30), entries: [
                        CalendarEntry(item: CalendarItemBo(subject: c, watchers: 12100), airing: AiringMinute(minutes: 23 * 60 + 30)),
                    ]),
                ],
                unknown: []
            )
        }

        let model = CalendarViewModel(
            container: container,
            previewWeekLoad: .ready(week, fromCache: false),
            previewSelectedWeekday: 4,
            previewProgressCounts: [
                s2.id: .known(unit: nil, current: 9, total: 24),
                s4.id: .known(unit: nil, current: 6, total: 28),
                s6.id: .known(unit: nil, current: 4, total: 12),
            ],
            previewCollectionMarks: CollectionMarks(types: [
                s2.id: .doing,
                s4.id: .doing,
                s5.id: .wish,
                s6.id: .doing,
                s7.id: .done,
                s9.id: .onHold,
            ]),
            previewFollowedSubjectIds: [s2.id, s4.id, s6.id]
        )
        model.displayMode = displayMode
        return model
    }
}

#Preview("Calendar - High Density Day Grid") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: true)
    let model = CalendarPreviewFixtures.makeLiveWeekModel(container: container, displayMode: .dayGrid)

    NavigationStack {
        CalendarScreen(
            previewModel: model,
            container: container,
            sessionOverride: .authenticated(CalendarPreviewFixtures.signedInAccount),
            previewNowMillis: CalendarPreviewFixtures.thursdayNightMillis,
            previewFeatures: AppFeatures(community: true, publicRatings: true, coverScores: true, friendMarks: true)
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Calendar - 7-Day Multi-Column Board") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: true)
    let model = CalendarPreviewFixtures.makeLiveWeekModel(container: container, displayMode: .weekBoard)

    NavigationStack {
        CalendarScreen(
            previewModel: model,
            container: container,
            sessionOverride: .authenticated(CalendarPreviewFixtures.signedInAccount),
            previewNowMillis: CalendarPreviewFixtures.thursdayNightMillis
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Calendar - Skeleton Loading") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: true)
    let model = CalendarViewModel(
        container: container,
        previewWeekLoad: .pending,
        previewSelectedWeekday: 4
    )

    NavigationStack {
        CalendarScreen(
            previewModel: model,
            container: container,
            sessionOverride: .authenticated(CalendarPreviewFixtures.signedInAccount),
            previewNowMillis: CalendarPreviewFixtures.thursdayNightMillis
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Calendar - Offline State") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: false)
    let model = CalendarViewModel(
        container: container,
        previewWeekLoad: .failed(.offline),
        previewSelectedWeekday: 4
    )

    NavigationStack {
        CalendarScreen(
            previewModel: model,
            container: container,
            sessionOverride: .unauthenticated,
            previewNowMillis: CalendarPreviewFixtures.thursdayNightMillis
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}
#endif
