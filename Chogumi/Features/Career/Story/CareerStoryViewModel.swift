import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import UIKit

/// 「我的生涯」故事式回顾状态机：
/// - 统一承接本人（`CollectionStore` + `LocalCareerStatistics`）与他人（`UserRepository` + `OtherUserCollectionsCache`）双路径；
/// - 驱动单章播放阶段（`.idle / .entering / .settled / .paused`）、内容域切换、年轮年份切换、封面预加载与离屏分享图渲染；
/// - 严守会话/代数取消防护，退出页面或切换账号立即作废在途任务并清空旧数据。
@Observable
@MainActor
final class CareerStoryViewModel {
    let userKey: String
    private let initialDisplayName: String
    private let container: AppContainer

    private(set) var statsLoad: Load<CareerStatistics> = .pending
    private(set) var loadedUser: UserBo?
    private(set) var selectedDomain: CareerStoryDomain = .all
    private(set) var currentIndex: Int = 0
    private(set) var phase: CareerStoryPhase = .idle
    private(set) var accumulatedElapsed: Double = 0
    private(set) var runAnchorDate: Date?
    private(set) var isPaused: Bool = false
    private(set) var isSceneActive: Bool = true
    private(set) var selectedRingYear: Int?
    private(set) var preloadedCovers: [String: UIImage] = [:]
    private(set) var isPreparingShare: Bool = false {
        didSet {
            if oldValue != isPreparingShare {
                syncShareSuspension()
            }
        }
    }
    var sharePayload: CareerStorySharePayload? {
        didSet {
            if (oldValue != nil) != (sharePayload != nil) {
                syncShareSuspension()
            }
        }
    }

    // 触感脉冲计数器（由 `CareerStoryScreen` 挂 `.sensoryFeedback` 统一派发）
    private(set) var hapticSelectionTrigger: Int = 0
    private(set) var hapticPostmarkTrigger: Int = 0
    private(set) var hapticSealTrigger: Int = 0

    @ObservationIgnored var onAutoAdvance: (@MainActor () -> Void)?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var playbackGeneration: UInt64 = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var preloadTask: Task<Void, Never>?
    @ObservationIgnored private var shareTask: Task<Void, Never>?
    @ObservationIgnored private var playbackEventsTask: Task<Void, Never>?
    @ObservationIgnored private var hasFiredPostmarkForChapter = false
    @ObservationIgnored private var hasFiredSealForChapter = false
    @ObservationIgnored private var isAutoAdvanceEnabled = true
    @ObservationIgnored private var isTransitionActive = false
    @ObservationIgnored private var isVerticalDismissDragging = false
    #if DEBUG
    @ObservationIgnored private var isPreviewFixture = false
    @ObservationIgnored private var previewIsSelfOverride: Bool?
    #endif

    init(
        userKey: String,
        displayName: String,
        container: AppContainer
    ) {
        self.userKey = userKey
        self.initialDisplayName = displayName
        self.container = container
    }

    #if DEBUG
    init(
        previewStatistics: CareerStatistics,
        domain: CareerStoryDomain = .all,
        displayName: String = CareerStoryFixtures.ownerHandle,
        isSelf: Bool = true,
        container: AppContainer
    ) {
        self.userKey = "1183252"
        self.initialDisplayName = displayName
        self.container = container
        self.statsLoad = .ready(previewStatistics, fromCache: false)
        self.selectedDomain = domain
        self.currentIndex = 0
        self.phase = .settled
        self.accumulatedElapsed = 60.0
        self.runAnchorDate = nil
        self.selectedRingYear = previewStatistics.collection(for: domain).rhythm?.rings.last?.year
        self.preloadedCovers = CareerStoryFixtures.previewCoverImages
        self.isPreviewFixture = true
        self.previewIsSelfOverride = isSelf
    }
    #endif

    isolated deinit {
        loadTask?.cancel()
        preloadTask?.cancel()
        shareTask?.cancel()
        playbackEventsTask?.cancel()
    }

    // MARK: - 派生属性

    var statistics: CareerStatistics? {
        statsLoad.valueOrNil
    }

    var isSelf: Bool {
        #if DEBUG
        if let override = previewIsSelfOverride {
            return override
        }
        #endif
        guard case .authenticated(let account) = container.sessionState else { return false }
        if !userKey.isEmpty, userKey.caseInsensitiveCompare(account.username) == .orderedSame {
            return true
        }
        if let uid = Int(userKey), uid > 0, uid == account.userId {
            return true
        }
        if let loaded = loadedUser, loaded.id == account.userId {
            return true
        }
        return false
    }

    var effectiveUsername: String {
        if let loaded = loadedUser?.username.trimmingCharacters(in: .whitespacesAndNewlines), !loaded.isEmpty {
            return loaded
        }
        if isSelf, case .authenticated(let account) = container.sessionState, !account.username.isEmpty {
            return account.username
        }
        return userKey
    }

    var effectiveDisplayName: String {
        if let loaded = loadedUser?.displayName.trimmingCharacters(in: .whitespacesAndNewlines), !loaded.isEmpty {
            return loaded
        }
        if isSelf,
           let profileName = container.currentUserProfile.valueOrNil?.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
           !profileName.isEmpty {
            return profileName
        }
        let fallback = initialDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? effectiveUsername : fallback
    }

    var handleText: String {
        let username = effectiveUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if username.isEmpty { return effectiveDisplayName }
        return username.hasPrefix("@") ? username : "@\(username)"
    }

    var publicRatings: Bool {
        container.resolvedFeatures.publicRatings
    }

    var availableChapters: [CareerStoryChapterID] {
        guard let statistics else { return [] }
        return CareerStoryPlanner.availableChapters(
            for: selectedDomain,
            statistics: statistics,
            isSelf: isSelf,
            publicRatings: publicRatings
        )
    }

    var currentChapter: CareerStoryChapterID? {
        let list = availableChapters
        guard list.indices.contains(currentIndex) else { return list.first }
        return list[currentIndex]
    }

    func isDaytimeWatchHours(for chapter: CareerStoryChapterID) -> Bool {
        guard let statistics, chapter == .watchHours else { return false }
        let nightShare = statistics.collection(for: selectedDomain).rhythm?.nightShare ?? 100
        return nightShare < 20
    }

    // MARK: - 加载生命周期

    func startIfNeeded(reduceMotion: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        if hasStarted {
            if !reduceMotion, phase == .entering, !isPaused, runAnchorDate == nil {
                resumeRunningClockIfAllowed(at: Date())
            }
            return
        }
        hasStarted = true
        loadStatistics(forceRefresh: false, reduceMotion: reduceMotion)
    }

    func retry(reduceMotion: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadStatistics(forceRefresh: true, reduceMotion: reduceMotion)
    }

    func handleSessionChange(reduceMotion: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        loadStatistics(forceRefresh: false, reduceMotion: reduceMotion)
    }

    /// 视图离开屏幕时立即作废在途加载代数并取消全部异步任务，避免关闭后继续分页拉取并滞留模型引用。
    /// 若仍在加载态下离开，则复位 `hasStarted` 以便视图重新出现时可恢复加载。
    func cancelActiveTasks() {
        loadGeneration &+= 1
        loadTask?.cancel()
        loadTask = nil
        preloadTask?.cancel()
        preloadTask = nil
        shareTask?.cancel()
        shareTask = nil
        cancelPlaybackEventsTask()
        freezeClock(at: Date())
        isTransitionActive = false
        isVerticalDismissDragging = false
        isPreparingShare = false
        if case .pending = statsLoad {
            hasStarted = false
        }
    }

    private func loadStatistics(forceRefresh: Bool, reduceMotion: Bool) {
        loadTask?.cancel()
        preloadTask?.cancel()
        shareTask?.cancel()
        cancelPlaybackEventsTask()
        loadGeneration &+= 1
        let gen = loadGeneration

        statsLoad = .pending
        loadedUser = nil
        preloadedCovers = [:]
        sharePayload = nil
        isPreparingShare = false
        phase = .idle
        accumulatedElapsed = 0
        runAnchorDate = nil
        isPaused = false
        isTransitionActive = false
        isVerticalDismissDragging = false
        hasFiredPostmarkForChapter = false
        hasFiredSealForChapter = false

        let currentYear = currentDisplayYear()
        let initialSelfMode = isSelf

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let outcome: Outcome<CareerStatistics>
                if initialSelfMode {
                    outcome = try await self.loadOwnStatistics(
                        currentYear: currentYear,
                        forceRefresh: forceRefresh
                    )
                } else {
                    outcome = try await self.loadOtherOrResolvedSelfStatistics(
                        currentYear: currentYear,
                        forceRefresh: forceRefresh
                    )
                }
                guard !Task.isCancelled, gen == self.loadGeneration else { return }

                switch outcome {
                case .success(let stats):
                    await self.applyLoadedStatistics(
                        stats,
                        generation: gen,
                        reduceMotion: reduceMotion
                    )
                case .failed(let failure):
                    self.statsLoad = .failed(failure)
                }
            } catch {
                // Cancelled
            }
        }
    }

    private func loadOwnStatistics(
        currentYear: Int,
        forceRefresh: Bool
    ) async throws(CancellationError) -> Outcome<CareerStatistics> {
        let collectionStore = container.collectionStore
        let statsRepo = container.localCareerStatistics

        let hasFullSync = await collectionStore.hasCompletedFullSync()
        if forceRefresh || !hasFullSync {
            let syncOutcome = try await collectionStore.syncAllUserCollections(force: forceRefresh)
            if case .failed(let failure) = syncOutcome {
                let stillSynced = await collectionStore.hasCompletedFullSync()
                if stillSynced {
                    let localOutcome = try await statsRepo.compute(
                        currentYear: currentYear,
                        displayTimeZone: BangumiSite.displayTimeZone
                    )
                    if case .success(let stats) = localOutcome, stats.overall.totalCount > 0 {
                        return .success(stats)
                    }
                }
                return .failed(failure)
            }
        }
        return try await statsRepo.compute(
            currentYear: currentYear,
            displayTimeZone: BangumiSite.displayTimeZone
        )
    }

    private func loadOtherOrResolvedSelfStatistics(
        currentYear: Int,
        forceRefresh: Bool
    ) async throws(CancellationError) -> Outcome<CareerStatistics> {
        var resolvedUser: UserBo?
        var userFailure: Failure?
        let stream = await container.userRepository.getUser(username: userKey, refresh: forceRefresh)
        // 消费完整个资料流：若缓存已过期，`cachedNetworkStream` 会在下一拍拉取最新资料，
        // 绝不能在首拍缓存上提前 `break`，否则会用旧 `subjectStats` 错误裁掉对方新增的内容域。
        for await state in stream {
            if Task.isCancelled { throw CancellationError() }
            switch state {
            case .pending:
                continue
            case .ready(let user, _):
                resolvedUser = user
                userFailure = nil
            case .failed(let failure):
                userFailure = failure
            }
        }

        if let user = resolvedUser {
            self.loadedUser = user
            // 若 `userKey` 是本人的别名/数字 ID，拿到完整资料后立即改走本人完整本地统计路径。
            if case .authenticated(let account) = container.sessionState, user.id == account.userId {
                return try await loadOwnStatistics(currentYear: currentYear, forceRefresh: forceRefresh)
            }

            let trimmed = user.username.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedUsername = trimmed.isEmpty ? effectiveUsername : trimmed
            let domainsToFetch = CareerStoryPlanner.domainsToFetch(
                subjectStats: user.subjectStats,
                profileRefreshFailed: userFailure != nil
            )
            return try await container.otherUserCollectionsCache.careerStatistics(
                for: resolvedUsername,
                subjectTypes: domainsToFetch,
                currentYear: currentYear,
                refresh: forceRefresh
            )
        }

        if let userFailure {
            return .failed(userFailure)
        }
        return .failed(.badResponse)
    }

    private func applyLoadedStatistics(
        _ stats: CareerStatistics,
        generation: UInt64,
        reduceMotion: Bool
    ) async {
        let initial = CareerStoryPlanner.initialDomain(in: stats)

        // 先在加载态下快速预热首屏核心封面（最多 0.45s），随后一次性切入就绪并启动播放，消除开屏黑闪。
        if stats.overall.totalCount > 0 {
            let heroURLs = Array(
                collectCoverURLs(forDomain: initial, aroundChapter: 0, statistics: stats).prefix(8)
            )
            await preloadCovers(rawURLs: heroURLs, maxBudgetSeconds: 0.45)
        }
        guard !Task.isCancelled, generation == loadGeneration else { return }

        selectedDomain = initial
        currentIndex = 0
        selectedRingYear = defaultRingYear(for: initial, statistics: stats)
        statsLoad = .ready(stats, fromCache: false)

        guard stats.overall.totalCount > 0 else {
            phase = .settled
            return
        }

        beginChapterPlayback(settledImmediately: reduceMotion)
        scheduleCoverPreload(around: 0)
    }

    // MARK: - 章节切换、暂停与锚点时钟

    /// 基于锚点时刻纯只读计算当前章累计秒数（逐帧零 `@Observable` 写入）。
    func currentElapsed(at now: Date) -> Double {
        CareerStoryPlaybackMath.currentElapsed(
            accumulatedElapsed: accumulatedElapsed,
            runAnchorDate: runAnchorDate,
            at: now
        )
    }

    func selectDomain(_ domain: CareerStoryDomain, reduceMotion: Bool = false) {
        guard let statistics else { return }
        guard CareerStoryPlanner.isDomainEnabled(domain, in: statistics) else { return }
        guard domain != selectedDomain else { return }

        selectedDomain = domain
        currentIndex = 0
        selectedRingYear = defaultRingYear(for: domain, statistics: statistics)
        isPaused = false
        isTransitionActive = false
        hapticSelectionTrigger += 1
        beginChapterPlayback(settledImmediately: reduceMotion, initialElapsed: 0)
        scheduleCoverPreload(around: 0)
    }

    func commitChapterIndex(
        _ index: Int,
        initialElapsed: Double = 0,
        reduceMotion: Bool = false
    ) {
        let chapters = availableChapters
        guard chapters.indices.contains(index) else { return }
        currentIndex = index
        isPaused = false
        isTransitionActive = false
        hapticSelectionTrigger += 1
        beginChapterPlayback(settledImmediately: reduceMotion, initialElapsed: initialElapsed)
        scheduleCoverPreload(around: index)
    }

    func replayCurrentChapter(reduceMotion: Bool = false) {
        isPaused = false
        isTransitionActive = false
        beginChapterPlayback(settledImmediately: reduceMotion, initialElapsed: 0)
    }

    func replayFromStart(reduceMotion: Bool = false) {
        commitChapterIndex(0, initialElapsed: 0, reduceMotion: reduceMotion)
    }

    func settleImmediately() {
        cancelPlaybackEventsTask()
        isPaused = false
        isTransitionActive = false
        isVerticalDismissDragging = false
        hasFiredPostmarkForChapter = true
        hasFiredSealForChapter = true
        accumulatedElapsed = 60.0
        runAnchorDate = nil
        phase = .settled
    }

    func stepRingYear(delta: Int, reduceMotion: Bool = false) {
        guard let statistics else { return }
        let rings = statistics.collection(for: selectedDomain).rhythm?.rings.filter { $0.activeDays > 0 } ?? []
        guard !rings.isEmpty else { return }
        let currentYear = selectedRingYear ?? rings.last?.year
        let currentIdx = rings.firstIndex(where: { $0.year == currentYear }) ?? (rings.count - 1)
        let nextIdx = currentIdx + delta
        guard rings.indices.contains(nextIdx) else { return }
        selectedRingYear = rings[nextIdx].year
        isTransitionActive = false
        hapticSelectionTrigger += 1
        beginChapterPlayback(settledImmediately: reduceMotion, initialElapsed: 0)
    }

    func setPaused(_ paused: Bool, at now: Date = Date()) {
        guard phase == .entering || phase == .paused else { return }
        guard isPaused != paused else { return }
        isPaused = paused
        if paused {
            freezeClock(at: now)
            cancelPlaybackEventsTask()
            phase = .paused
        } else {
            resumeFromPauseOrSuspension(at: now)
        }
    }

    func setTransitionActive(_ active: Bool, at now: Date = Date()) {
        guard isTransitionActive != active else { return }
        isTransitionActive = active
        if active {
            freezeClock(at: now)
            cancelPlaybackEventsTask()
        } else if !isPaused, phase == .entering {
            resumeRunningClockIfAllowed(at: now)
        }
    }

    func setVerticalDismissDragging(_ dragging: Bool, at now: Date = Date()) {
        guard isVerticalDismissDragging != dragging else { return }
        isVerticalDismissDragging = dragging
        if dragging {
            freezeClock(at: now)
            cancelPlaybackEventsTask()
        } else if !isPaused, phase == .entering {
            resumeRunningClockIfAllowed(at: now)
        }
    }

    func setSceneActive(_ active: Bool, at now: Date = Date()) {
        guard isSceneActive != active else { return }
        isSceneActive = active
        if !active {
            freezeClock(at: now)
            cancelPlaybackEventsTask()
        } else if !isPaused, phase == .entering {
            resumeRunningClockIfAllowed(at: now)
        }
    }

    func updateAutoAdvancePolicy(enabled: Bool, reduceMotion: Bool, at now: Date = Date()) {
        if reduceMotion, phase == .entering || phase == .paused {
            settleImmediately()
            return
        }
        guard isAutoAdvanceEnabled != enabled else { return }
        isAutoAdvanceEnabled = enabled
        guard phase == .entering || phase == .paused else { return }
        if !isPaused {
            freezeClock(at: now)
            cancelPlaybackEventsTask()
            resumeFromPauseOrSuspension(at: now)
        }
    }

    func makeChapterContext(
        for chapterIndex: Int,
        statistics: CareerStatistics,
        at now: Date = Date(),
        phaseOverride: CareerStoryPhase? = nil,
        elapsedOverride: Double? = nil,
        reduceMotion: Bool
    ) -> CareerStoryChapterContext {
        let effectivePhase = phaseOverride ?? (chapterIndex == currentIndex ? phase : .idle)
        let effectiveTime = elapsedOverride ?? (chapterIndex == currentIndex ? currentElapsed(at: now) : 0)
        return CareerStoryChapterContext(
            domain: selectedDomain,
            statistics: statistics,
            displayName: effectiveDisplayName,
            handleText: handleText,
            isSelf: isSelf,
            publicRatings: publicRatings,
            phase: effectivePhase,
            elapsed: effectiveTime,
            reduceMotion: reduceMotion,
            isShareExport: false,
            selectedRingYear: selectedRingYear,
            preloadedCovers: preloadedCovers,
            onSelectDomain: { [weak self] domain in
                self?.selectDomain(domain, reduceMotion: reduceMotion)
            },
            onStepRingYear: { [weak self] delta in
                self?.stepRingYear(delta: delta, reduceMotion: reduceMotion)
            },
            onShare: { [weak self] in
                self?.prepareShareCard()
            },
            onReplay: { [weak self] in
                self?.replayFromStart(reduceMotion: reduceMotion)
            }
        )
    }

    // MARK: - 分享卡片导出

    func prepareShareCard() {
        guard let statistics, !isPreparingShare else { return }
        isPreparingShare = true
        shareTask?.cancel()

        let gen = loadGeneration
        let domain = selectedDomain
        let stats = statistics.collection(for: domain)
        let personaCoverURLs = (stats.topRated.prefix(5).map(\.subject.coverURL)
            + stats.coverPicks.prefix(14).map(\.coverURL)).compactMap { $0 }

        shareTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isPreparingShare = false }
            await self.preloadCovers(rawURLs: personaCoverURLs, maxBudgetSeconds: 3.0)
            guard !Task.isCancelled, gen == self.loadGeneration else { return }
            if let image = CareerStoryShareCard.renderImage(
                domain: domain,
                statistics: statistics,
                displayName: self.effectiveDisplayName,
                handleText: self.handleText,
                isSelf: self.isSelf,
                publicRatings: self.publicRatings,
                preloadedCovers: self.preloadedCovers
            ) {
                self.sharePayload = CareerStorySharePayload(image: image)
            }
        }
    }

    // MARK: - 内部辅助与封面预加载

    private var isClockExternallySuspended: Bool {
        !isSceneActive
            || isPreparingShare
            || sharePayload != nil
            || isTransitionActive
            || isVerticalDismissDragging
    }

    private func beginChapterPlayback(settledImmediately: Bool, initialElapsed: Double = 0.0) {
        cancelPlaybackEventsTask()
        if settledImmediately {
            hasFiredPostmarkForChapter = true
            hasFiredSealForChapter = true
            accumulatedElapsed = 60.0
            runAnchorDate = nil
            phase = .settled
            return
        }

        let startElapsed = max(0.0, initialElapsed)
        hasFiredPostmarkForChapter = startElapsed >= CareerStoryPlaybackMath.postmarkMilestoneSeconds
        hasFiredSealForChapter = startElapsed >= CareerStoryPlaybackMath.sealMilestoneSeconds
        accumulatedElapsed = startElapsed
        runAnchorDate = nil

        if isPaused {
            phase = .paused
        } else {
            resumeFromPauseOrSuspension(at: Date())
        }
    }

    private func freezeClock(at now: Date) {
        guard runAnchorDate != nil else { return }
        accumulatedElapsed = currentElapsed(at: now)
        runAnchorDate = nil
    }

    private func cancelPlaybackEventsTask() {
        playbackGeneration &+= 1
        playbackEventsTask?.cancel()
        playbackEventsTask = nil
    }

    private func syncShareSuspension() {
        if isPreparingShare || sharePayload != nil {
            freezeClock(at: Date())
            cancelPlaybackEventsTask()
        } else if !isPaused, phase == .entering {
            resumeRunningClockIfAllowed(at: Date())
        }
    }

    private func resumeFromPauseOrSuspension(at now: Date) {
        guard let chapter = currentChapter else {
            runAnchorDate = nil
            return
        }
        let elapsed = currentElapsed(at: now)
        if !isAutoAdvanceEnabled, elapsed >= CareerStoryPlaybackMath.nonAutoAdvanceFreezeSeconds {
            runAnchorDate = nil
            phase = .paused
            return
        }
        if isAutoAdvanceEnabled,
           let dwell = CareerStoryPresentation.dwellSeconds(for: chapter),
           elapsed >= dwell,
           currentIndex + 1 >= availableChapters.count {
            runAnchorDate = nil
            phase = .paused
            return
        }
        phase = .entering
        resumeRunningClockIfAllowed(at: now)
    }

    private func resumeRunningClockIfAllowed(at now: Date) {
        guard phase == .entering, !isPaused, !isClockExternallySuspended else {
            return
        }
        if runAnchorDate == nil {
            runAnchorDate = now
        }
        schedulePlaybackEvents()
    }

    private func schedulePlaybackEvents() {
        cancelPlaybackEventsTask()
        guard phase == .entering,
              !isPaused,
              !isClockExternallySuspended,
              runAnchorDate != nil,
              currentChapter != nil else {
            return
        }

        let generation = playbackGeneration
        playbackEventsTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self,
                      generation == self.playbackGeneration,
                      self.phase == .entering,
                      !self.isPaused,
                      !self.isClockExternallySuspended,
                      self.runAnchorDate != nil,
                      let chapter = self.currentChapter else {
                    return
                }

                let now = Date()
                let elapsed = self.currentElapsed(at: now)
                let hasNext = self.currentIndex + 1 < self.availableChapters.count
                guard let next = CareerStoryPlaybackMath.nextMilestone(
                    for: chapter,
                    elapsed: elapsed,
                    hasFiredPostmark: self.hasFiredPostmarkForChapter,
                    hasFiredSeal: self.hasFiredSealForChapter,
                    autoAdvanceEnabled: self.isAutoAdvanceEnabled,
                    hasNextChapter: hasNext
                ) else {
                    return
                }

                if next.delaySeconds > CareerStoryPlaybackMath.milestoneDueToleranceSeconds {
                    try? await Task.sleep(for: .seconds(next.delaySeconds))
                    guard !Task.isCancelled else { return }
                    continue
                }

                switch next.kind {
                case .postmarkHaptic:
                    self.hasFiredPostmarkForChapter = true
                    self.hapticPostmarkTrigger += 1
                case .sealHaptic:
                    self.hasFiredSealForChapter = true
                    self.hapticSealTrigger += 1
                case .autoAdvance:
                    self.freezeClock(at: Date())
                    self.onAutoAdvance?()
                    return
                case .freezeLoopAtEnd:
                    self.freezeClock(at: Date())
                    self.phase = .paused
                    return
                }
            }
        }
    }

    private func defaultRingYear(for domain: CareerStoryDomain, statistics: CareerStatistics) -> Int? {
        statistics.collection(for: domain).rhythm?.rings.filter { $0.activeDays > 0 }.last?.year
    }

    private func currentDisplayYear() -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        return calendar.component(.year, from: Date())
    }

    private func scheduleCoverPreload(around index: Int) {
        guard let statistics else { return }
        let urls = collectCoverURLs(forDomain: selectedDomain, aroundChapter: index, statistics: statistics)
        guard !urls.isEmpty else { return }
        preloadTask?.cancel()
        preloadTask = Task { [weak self] in
            await self?.preloadCovers(rawURLs: urls, maxBudgetSeconds: 4.0)
        }
    }

    private func collectCoverURLs(
        forDomain domain: CareerStoryDomain,
        aroundChapter index: Int,
        statistics: CareerStatistics
    ) -> [String] {
        let stats = statistics.collection(for: domain)
        let chapters = CareerStoryPlanner.availableChapters(
            for: domain,
            statistics: statistics,
            isSelf: isSelf,
            publicRatings: publicRatings
        )
        let end = min(chapters.count, index + 3)
        let window = index < end ? Array(chapters[index..<end]) : []

        var rawURLs: [String] = []
        for chapter in window {
            switch chapter {
            case .opening:
                rawURLs.append(contentsOf: stats.coverPicks.prefix(24).compactMap(\.coverURL))
            case .bookshelf:
                if let url = stats.longestBookSeries?.subject.coverURL {
                    rawURLs.append(url)
                }
            case .topRated:
                rawURLs.append(contentsOf: stats.topRated.prefix(5).compactMap(\.subject.coverURL))
            case .formStamps:
                let stamps = CareerStoryPlanner.formStamps(for: domain, statistics: statistics)
                rawURLs.append(contentsOf: stamps.compactMap(\.coverSubject?.coverURL))
            case .niche:
                rawURLs.append(contentsOf: (stats.popularity?.niche ?? []).prefix(3).compactMap(\.coverURL))
            case .timeMachine:
                if let url = oldestSubject(timeMachine: stats.timeMachine)?.subject.coverURL {
                    rawURLs.append(url)
                }
                if let url = newestSubject(timeMachine: stats.timeMachine)?.subject.coverURL {
                    rawURLs.append(url)
                }
            case .persona:
                rawURLs.append(contentsOf: stats.topRated.prefix(5).compactMap(\.subject.coverURL))
                rawURLs.append(contentsOf: stats.coverPicks.prefix(14).compactMap(\.coverURL))
            default:
                break
            }
        }

        var seen = Set<String>()
        return rawURLs.filter { url in
            !url.isEmpty && preloadedCovers[url] == nil && seen.insert(url).inserted
        }
    }

    private nonisolated struct PreloadItem: Hashable, Sendable {
        let raw: String
        let url: URL
    }

    private func preloadCovers(rawURLs: [String], maxBudgetSeconds: Double) async {
        let generation = loadGeneration
        let provider = container.imageDataProvider
        let resolver = container.mediaURLResolver
        let maxPixelSize = CareerStoryCover.preloadMaxPixelSize
        var seen = Set<String>()
        let pending: [PreloadItem] = rawURLs.compactMap { raw in
            guard !raw.isEmpty, preloadedCovers[raw] == nil, seen.insert(raw).inserted,
                  let url = resolver.coverURL(raw: raw, quality: .default, widthPx: maxPixelSize) else {
                return nil
            }
            return PreloadItem(raw: raw, url: url)
        }
        guard !pending.isEmpty else { return }

        let budget = max(0, maxBudgetSeconds)
        let loaded = await CareerStoryBoundedPreloader.run(
            keys: pending,
            maxConcurrent: 4,
            waitDeadline: {
                if budget > 0 {
                    try? await Task.sleep(for: .seconds(budget))
                }
            },
            load: { item in
                await DecodedImageMemoryCache.shared.preload(
                    url: item.url, maxPixelSize: maxPixelSize, imageProvider: provider
                )?.primaryCGImage
            }
        )
        guard !Task.isCancelled, generation == loadGeneration else { return }
        for (item, image) in loaded {
            preloadedCovers[item.raw] = UIImage(cgImage: image)
        }
    }
}
