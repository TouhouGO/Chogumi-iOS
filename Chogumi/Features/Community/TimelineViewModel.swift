import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 好友 / 全站动态流与详情状态模型（圈子「动态」频道与个人时间线复用）

@Observable
@MainActor
final class TimelineViewModel {
    let container: AppContainer
    /// 非空时锁定为指定用户的公开个人时间线（`TimelineMode.user`），空时为圈子「动态」频道（好友 / 全站）。
    let userScopeUsername: String?

    var filter: TimelineFilter = .all
    private(set) var feedScope: TimelineFeedScope = .friends

    private(set) var friendsFeed: PagedList<TimelineItemBo> = PagedList()
    private(set) var globalFeed: PagedList<TimelineItemBo> = PagedList()
    private(set) var friendIds: Set<Int> = []
    private(set) var scanningModes: Set<TimelineMode> = []
    private(set) var resumeAfterIds: [TimelineMode: Int64] = [:]
    private(set) var blockedUsers: BlockedUsers? {
        didSet { refreshDetailReading() }
    }

    // MARK: 删除动态

    var pendingDeleteItem: TimelineItemBo?
    private(set) var isDeletingItem = false
    /// 删除确认落地到当前可见动态列表后递增，供视图稳定绑定删项退场而不与异步流竞争。
    private(set) var deleteCommitVersion: UInt64 = 0
    private(set) var lastDeletedItemId: Int64?
    @ObservationIgnored private var deletingTargetId: Int64?

    // MARK: 发动态草稿与人机验证

    var isStatusComposerPresented = false
    var statusComposerText = ""
    private(set) var isPublishingStatus = false
    private(set) var hasSavedStatusDraft = false
    var isStatusTurnstilePresented = false

    // MARK: 动态详情面板（回复楼层 / 贴贴 / 折叠回复坞）

    private(set) var detailState = TimelineDetailState() {
        didSet { refreshDetailReading() }
    }
    private(set) var detailFallbackItem: TimelineItemBo? {
        didSet { refreshDetailReading() }
    }
    private(set) var detailRepliesLoad: Load<[CommentThreadBo]> = .pending {
        didSet { refreshDetailReading() }
    }
    private(set) var isRefreshingDetailReplies = false
    var detailReplySort: TopicSort = .floor {
        didSet { refreshDetailReading() }
    }
    var detailReplyOpOnly = false {
        didSet { refreshDetailReading() }
    }
    private(set) var detailReading: FloorReading = FloorReading(firstIsPost: false)
    @ObservationIgnored private var detailReadingCache = FloorReadingCache(firstIsPost: false)
    let detailReplyComposer = ReaderReplyComposerStore()
    var detailQuoteJumpState = QuoteJumpReturnState()
    var isDetailReplyTurnstilePresented = false

    @ObservationIgnored private let statusDraftHelper: CommentReplyDraftHelper
    @ObservationIgnored private let replyDraftHelper: CommentReplyDraftHelper
    @ObservationIgnored private var statusDraftGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var replyDraftGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var statusDraftGeneration: UInt64 = 0
    @ObservationIgnored private var statusComposerGeneration: UInt64 = 0
    @ObservationIgnored private var replyDraftGeneration: UInt64 = 0
    @ObservationIgnored private var detailSessionGeneration: UInt64 = 0
    @ObservationIgnored private var pendingStatusSubmit: (text: String, expectedSession: AccountSession)?
    @ObservationIgnored private var pendingReplySubmitPayload: (
        timelineId: Int64,
        text: String,
        replyTo: Int,
        draftKey: String,
        sessionGen: UInt64,
        expectedSession: AccountSession
    )?

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var friendsFeedTask: Task<Void, Never>?
    @ObservationIgnored private var globalFeedTask: Task<Void, Never>?
    @ObservationIgnored private var friendsListTask: Task<Void, Never>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var scanTasks: [TimelineMode: Task<Void, Never>] = [:]
    @ObservationIgnored private var detailRepliesTask: Task<Void, Never>?
    @ObservationIgnored private var detailRepliesGeneration: UInt64 = 0
    @ObservationIgnored private var statusDraftPresenceTask: Task<Void, Never>?
    @ObservationIgnored private var statusDraftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var statusDraftRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var replyDraftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var replyDraftRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var statusEditingSession: SessionState?
    @ObservationIgnored private var replyEditingSession: SessionState?

    #if DEBUG
    @ObservationIgnored let isPreviewFixture: Bool
    #endif

    init(container: AppContainer, userScopeUsername: String? = nil) {
        self.container = container
        let trimmedUser = userScopeUsername?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userScopeUsername = (trimmedUser?.isEmpty == false) ? trimmedUser : nil
        self.statusDraftHelper = CommentReplyDraftHelper(
            draftRepository: container.draftRepository,
            kind: .timeline
        )
        self.replyDraftHelper = CommentReplyDraftHelper(
            draftRepository: container.draftRepository,
            kind: .timelineReply
        )
        #if DEBUG
        self.isPreviewFixture = false
        #endif
    }

    #if DEBUG
    init(
        previewContainer: AppContainer,
        userScopeUsername: String? = nil,
        feedScope: TimelineFeedScope = .friends,
        friendsFeed: PagedList<TimelineItemBo> = PagedList(isLoading: false),
        globalFeed: PagedList<TimelineItemBo> = PagedList(isLoading: false),
        friendIds: Set<Int> = []
    ) {
        self.container = previewContainer
        let trimmedUser = userScopeUsername?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userScopeUsername = (trimmedUser?.isEmpty == false) ? trimmedUser : nil
        self.feedScope = feedScope
        self.friendsFeed = friendsFeed
        self.globalFeed = globalFeed
        self.friendIds = friendIds
        self.blockedUsers = BlockedUsers.none
        self.statusDraftHelper = CommentReplyDraftHelper(
            draftRepository: previewContainer.draftRepository,
            kind: .timeline
        )
        self.replyDraftHelper = CommentReplyDraftHelper(
            draftRepository: previewContainer.draftRepository,
            kind: .timelineReply
        )
        self.isPreviewFixture = true
    }
    #endif

    isolated deinit {
        friendsFeedTask?.cancel()
        globalFeedTask?.cancel()
        friendsListTask?.cancel()
        blocklistTask?.cancel()
        for task in scanTasks.values {
            task.cancel()
        }
        detailRepliesTask?.cancel()
        statusDraftPresenceTask?.cancel()
        statusDraftRestoreTask?.cancel()
        replyDraftRestoreTask?.cancel()
    }

    // MARK: - 派生展示态

    var effectiveFeedScope: TimelineFeedScope {
        TimelineFeedScope.resolvedScope(
            selected: feedScope,
            isAuthenticated: container.isAuthenticated
        )
    }

    var activeQuery: TimelineQuery {
        if let userScopeUsername {
            return TimelineQuery(mode: .user, username: userScopeUsername)
        }
        return TimelineQuery(mode: effectiveFeedScope.queryMode)
    }

    var activeFeed: PagedList<TimelineItemBo> {
        if userScopeUsername != nil {
            return friendsFeed
        }
        return switch effectiveFeedScope {
        case .friends: friendsFeed
        case .all: globalFeed
        }
    }

    func showsFriendBadge(for authorUid: Int) -> Bool {
        guard userScopeUsername == nil else { return false }
        return TimelineFeedScope.showsFriendBadge(
            for: authorUid,
            effectiveScope: effectiveFeedScope,
            isAuthenticated: container.isAuthenticated,
            friendIds: friendIds
        )
    }

    var isScanningActive: Bool {
        scanningModes.contains(activeQuery.mode)
    }

    var isScanPausedForActive: Bool {
        TimelineScanBudget.isPaused(
            items: activeFeed.items,
            filter: filter,
            resumeAfterId: resumeAfterIds[activeQuery.mode]
        )
    }

    var filteredActiveItems: [TimelineItemBo] {
        activeFeed.items.filter { filter.accepts($0) }
    }

    var groupedActiveUsers: [TimelineUserGroup] {
        groupConsecutiveTimelineByUser(mergeConsecutiveTimelineItems(filteredActiveItems))
    }

    var activeDetailItem: TimelineItemBo? {
        guard let detailId = detailState.id else { return nil }
        return activeFeed.items.first(where: { $0.id == detailId })
            ?? friendsFeed.items.first(where: { $0.id == detailId })
            ?? globalFeed.items.first(where: { $0.id == detailId })
            ?? detailFallbackItem
    }

    var isDetailPresented: Bool {
        detailState.id != nil && activeDetailItem != nil
    }

    private func refreshDetailReading() {
        let threads = detailRepliesLoad.valueOrNil ?? []
        let opCreatorId = activeDetailItem?.uid
        if detailReadingCache.update(
            threads: threads,
            opCreatorId: opCreatorId,
            sort: detailReplySort,
            opOnly: detailReplyOpOnly,
            blocked: blockedUsers
        ) {
            detailReading = detailReadingCache.reading
        }
    }

    // MARK: - 生命周期与流观察

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        if !hasStarted {
            hasStarted = true
            startObservers()
        }
        openActiveScopeIfEmpty()
        if container.isAuthenticated {
            refreshSavedStatusDraftPresence()
        }
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        flushDraftsOnDisappear()
        statusDraftGeneration &+= 1
        statusComposerGeneration &+= 1
        replyDraftGeneration &+= 1
        detailSessionGeneration &+= 1
        statusDraftPresenceTask?.cancel()
        statusDraftRestoreTask?.cancel()
        replyDraftRestoreTask?.cancel()
        statusDraftHelper.resetOwner()
        replyDraftHelper.resetOwner()
        statusDraftGate.reset()
        replyDraftGate.reset()
        statusEditingSession = nil
        replyEditingSession = nil
        statusComposerText = ""
        isStatusComposerPresented = false
        hasSavedStatusDraft = false
        isPublishingStatus = false
        pendingStatusSubmit = nil
        isStatusTurnstilePresented = false
        detailReplyComposer.isSending = false
        pendingReplySubmitPayload = nil
        isDetailReplyTurnstilePresented = false
        resumeAfterIds.removeAll()
        for task in scanTasks.values {
            task.cancel()
        }
        scanTasks.removeAll()
        scanningModes.removeAll()

        if !container.isAuthenticated {
            closeDetail()
            friendIds = []
            feedScope = .friends
            openActiveScopeIfEmpty()
            return
        }
        if let detailId = detailState.id {
            detailReplyComposer.reset()
            restoreReplyDraft(
                timelineId: detailId,
                postId: 0,
                expectedSessionGen: detailSessionGeneration
            )
        }
        openActiveScopeIfEmpty()
        refreshSavedStatusDraftPresence()
    }

    func selectFeedScope(_ nextScope: TimelineFeedScope) {
        guard userScopeUsername == nil else { return }
        switch nextScope {
        case .friends:
            container.makeLoginGate().run { [weak self] in
                self?.applyFeedScope(.friends)
            }
        case .all:
            applyFeedScope(.all)
        }
    }

    private func applyFeedScope(_ nextScope: TimelineFeedScope) {
        let resolved = TimelineFeedScope.resolvedScope(
            selected: nextScope,
            isAuthenticated: container.isAuthenticated
        )
        guard feedScope != resolved else { return }
        feedScope = resolved
        resumeAfterIds.removeValue(forKey: resolved.queryMode)
        openActiveScopeIfEmpty()
    }

    func selectFilter(_ nextFilter: TimelineFilter) {
        guard filter != nextFilter else { return }
        filter = nextFilter
        resumeAfterIds.removeAll()
        scanIfNoneListed(query: activeQuery)
    }

    // MARK: - 加载、刷新、扫描续取与删除

    func openActiveScopeIfEmpty() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let query = activeQuery
        let repo = container.timelineRepository
        Task { [weak self] in
            if repo.currentState(for: query).items.isEmpty {
                _ = await repo.refresh(query, userInitiated: false)
            }
            guard let self, !Task.isCancelled else { return }
            self.scanIfNoneListed(query: query)
        }
    }

    func refreshActive() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let query = activeQuery
        resumeAfterIds.removeValue(forKey: query.mode)
        let failure = await container.timelineRepository.refresh(query, userInitiated: true)
        if let failure, failure != .sessionChanged, failure != .notLoggedIn {
            container.failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.refreshActive() }
            }
        }
        scanIfNoneListed(query: query)
    }

    func retryActive() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        Task { [weak self] in
            await self?.refreshActive()
        }
    }

    /// 触底自动续取、翻页出错显式重试或点击「继续往前找」：遵循 `SCAN_BUDGET = 400` 扫描状态机，避免稀疏分类无限滚接口。
    func loadMoreActive() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadMore(query: activeQuery, retryFailedPage: true)
    }

    private func loadMore(query: TimelineQuery, retryFailedPage: Bool) {
        let mode = query.mode
        guard !scanningModes.contains(mode) else { return }

        let repo = container.timelineRepository
        let currentItems = repo.currentState(for: query).items
        if TimelineScanBudget.isPaused(items: currentItems, filter: filter, resumeAfterId: resumeAfterIds[mode]) {
            guard let anchorId = currentItems.last?.id else { return }
            resumeAfterIds[mode] = anchorId
        }

        scanningModes.insert(mode)
        scanTasks[mode]?.cancel()
        scanTasks[mode] = Task { [weak self] in
            defer {
                self?.scanningModes.remove(mode)
                self?.scanTasks.removeValue(forKey: mode)
            }
            var allowRetry = retryFailedPage
            while !Task.isCancelled {
                guard let self else { return }
                let before = repo.currentState(for: query)
                guard TimelineScanBudget.shouldInvokeLoadMore(
                    hasNextOffset: before.nextOffset != nil,
                    hasLoadMoreError: before.loadMoreError != nil,
                    retryFailedPage: allowRetry
                ) else {
                    return
                }
                allowRetry = false
                let beforeIds = Set(before.items.map(\.id))
                await repo.loadMore(query)
                guard !Task.isCancelled else { return }
                let after = repo.currentState(for: query)
                if after.loadMoreError != nil || after.nextOffset == nil {
                    return
                }
                let added = after.items.filter { !beforeIds.contains($0.id) }
                if added.isEmpty {
                    return
                }
                if added.contains(where: { self.filter.accepts($0) }) {
                    return
                }
                if TimelineScanBudget.isPaused(
                    items: after.items,
                    filter: self.filter,
                    resumeAfterId: self.resumeAfterIds[mode]
                ) {
                    return
                }
            }
        }
    }

    private func scanIfNoneListed(query: TimelineQuery) {
        let state = container.timelineRepository.currentState(for: query)
        guard state.error == nil,
              !state.items.isEmpty,
              !state.items.contains(where: { filter.accepts($0) }) else {
            return
        }
        loadMore(query: query, retryFailedPage: false)
    }

    func confirmDeleteOwnItem() {
        guard let target = pendingDeleteItem, !isDeletingItem,
              let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        pendingDeleteItem = nil
        isDeletingItem = true
        deletingTargetId = target.id
        let repo = container.timelineRepository

        Task { [weak self] in
            defer {
                self?.isDeletingItem = false
                if self?.deletingTargetId == target.id {
                    self?.deletingTargetId = nil
                }
            }
            do {
                let outcome = try await repo.delete(id: target.id, expectedSession: actionSession)
                guard let self else { return }
                switch outcome {
                case .success:
                    let beforeActiveCount = self.activeFeed.items.count
                    if !self.friendsFeed.items.isEmpty {
                        self.friendsFeed.items.removeAll { $0.id == target.id }
                    }
                    if !self.globalFeed.items.isEmpty {
                        self.globalFeed.items.removeAll { $0.id == target.id }
                    }
                    self.lastDeletedItemId = target.id
                    if self.deletingTargetId == target.id {
                        self.deletingTargetId = nil
                        if self.activeFeed.items.count != beforeActiveCount {
                            self.deleteCommitVersion &+= 1
                        }
                    }
                    if self.detailState.id == target.id {
                        self.closeDetail()
                    }
                case .failed(let failure):
                    self.deletingTargetId = nil
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    // MARK: - 发动态（含草稿与 Turnstile 验证）

    func openStatusComposer() {
        container.makeLoginGate().run { [weak self] in
            guard let self else { return }
            self.statusComposerGeneration &+= 1
            self.isStatusTurnstilePresented = false
            self.pendingStatusSubmit = nil
            self.isStatusComposerPresented = true
            self.restoreStatusDraft()
        }
    }

    func dismissStatusComposer() {
        flushStatusDraftIfNeeded()
        isStatusTurnstilePresented = false
        pendingStatusSubmit = nil
        isStatusComposerPresented = false
    }

    func handleStatusComposerDismissed() {
        guard !isStatusComposerPresented else { return }
        isStatusTurnstilePresented = false
        pendingStatusSubmit = nil
        flushStatusDraftIfNeeded()
    }

    func handleStatusComposerTextChanged(_ next: String) {
        statusDraftGate.markUserEdited()
        hasSavedStatusDraft = !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard let session = container.accountSession, session.isAuthenticated else { return }
        statusEditingSession = session.sessionState
        statusDraftHelper.recordEdit(
            key: "",
            text: next,
            expectedSession: session
        )
    }

    func requestSubmitStatus() {
        let trimmed = statusComposerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= timelineTextLimit,
              !isPublishingStatus,
              let expectedSession = container.submissionSession(for: statusEditingSession) else {
            return
        }
        pendingStatusSubmit = (trimmed, expectedSession)
        isStatusTurnstilePresented = true
    }

    func cancelStatusTurnstile() {
        isStatusTurnstilePresented = false
        pendingStatusSubmit = nil
    }

    func completeStatusTurnstile(token: String) {
        isStatusTurnstilePresented = false
        guard let payload = pendingStatusSubmit else { return }
        pendingStatusSubmit = nil
        submitStatus(text: payload.text, turnstileToken: token, expectedSession: payload.expectedSession)
    }

    private func submitStatus(text: String, turnstileToken: String, expectedSession: AccountSession) {
        guard !isPublishingStatus else { return }
        let composerGen = statusComposerGeneration
        isPublishingStatus = true
        let repo = container.timelineRepository

        Task { [weak self] in
            defer {
                if self?.statusComposerGeneration == composerGen {
                    self?.isPublishingStatus = false
                }
            }
            guard let self else { return }
            do {
                let validation = try await self.statusDraftHelper.bindIfNeeded(expectedSession: expectedSession)
                let validatedOwner: DraftOwner
                switch validation {
                case .success(let owner):
                    validatedOwner = owner
                case .failed(let failure):
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                    return
                }
                let outcome = try await repo.publish(text: text, turnstileToken: turnstileToken, expectedSession: expectedSession)
                switch outcome {
                case .success:
                    await self.statusDraftHelper.discardPostDraft(owner: validatedOwner, key: "")
                    if self.statusComposerGeneration == composerGen {
                        self.statusComposerText = ""
                        self.hasSavedStatusDraft = false
                        self.statusDraftGate.reset()
                        self.statusEditingSession = nil
                        self.isStatusComposerPresented = false
                    }
                case .failed(let failure):
                    if failure.mayHaveReachedServer {
                        await repo.refreshLoadedFeeds()
                    }
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    // MARK: - 动态详情面板（回复加载、贴贴、楼层回复与草稿）

    func openDetail(item: TimelineItemBo) {
        flushReplyDraftIfNeeded()
        detailSessionGeneration &+= 1
        replyDraftRestoreTask?.cancel()
        isDetailReplyTurnstilePresented = false
        pendingReplySubmitPayload = nil
        detailFallbackItem = item
        detailState = detailState.opened(item: item)
        detailRepliesLoad = .pending
        detailReplySort = .floor
        detailReplyOpOnly = false
        detailReplyComposer.reset()
        detailQuoteJumpState.clear()
        replyDraftGate.reset()
        replyEditingSession = nil
        loadDetailReplies(id: item.id, isRefresh: false)
        if container.isAuthenticated {
            restoreReplyDraft(timelineId: item.id, postId: 0, expectedSessionGen: detailSessionGeneration)
        }
    }

    func closeDetail() {
        flushReplyDraftIfNeeded()
        detailSessionGeneration &+= 1
        detailRepliesTask?.cancel()
        detailRepliesTask = nil
        replyDraftRestoreTask?.cancel()
        replyDraftGate.reset()
        replyEditingSession = nil
        detailState = detailState.closed()
        detailFallbackItem = nil
        detailReplyComposer.reset()
        detailQuoteJumpState.clear()
        isDetailReplyTurnstilePresented = false
        pendingReplySubmitPayload = nil
    }

    func reloadDetailReplies() async {
        guard let id = detailState.id else { return }
        loadDetailReplies(id: id, isRefresh: true)
        if let task = detailRepliesTask {
            await task.value
        }
    }

    func toggleDetailReaction(value: Int?) {
        guard let item = activeDetailItem,
              item.reactionTarget != nil,
              !detailState.hasPendingReaction else {
            return
        }
        let targetId = item.id
        let sessionGen = detailSessionGeneration
        container.makeLoginGate().run { [weak self] in
            guard let self, self.detailSessionGeneration == sessionGen,
                  let actionSession = self.container.accountSession, actionSession.isAuthenticated else { return }
            self.detailState = self.detailState.reacting(value: value)
            let repo = self.container.timelineRepository
            Task { [weak self] in
                do {
                    let outcome = try await repo.react(id: targetId, value: value, expectedSession: actionSession)
                    guard let self else { return }
                    if self.detailSessionGeneration == sessionGen {
                        self.detailState = self.detailState.reactionSettled()
                    }
                    if case .failed(let failure) = outcome {
                        if failure == .notLoggedIn {
                            self.container.requestLogin()
                        } else if failure != .sessionChanged {
                            self.container.failureNotices.post(failure: failure)
                        }
                    }
                } catch {
                    if self?.detailSessionGeneration == sessionGen {
                        self?.detailState = self?.detailState.reactionSettled() ?? TimelineDetailState()
                    }
                }
            }
        }
    }

    func selectDetailReplyTarget(_ target: ReaderReplyTarget?) {
        guard !detailReplyComposer.isSending, let timelineId = detailState.id else { return }
        guard let target else {
            applyDetailReplyTarget(nil, timelineId: timelineId)
            return
        }
        let sessionGen = detailSessionGeneration
        container.makeLoginGate().run { [weak self] in
            guard let self,
                  self.detailSessionGeneration == sessionGen,
                  self.detailState.id == timelineId else {
                return
            }
            self.applyDetailReplyTarget(target, timelineId: timelineId)
        }
    }

    private func applyDetailReplyTarget(_ target: ReaderReplyTarget?, timelineId: Int64) {
        if target == detailReplyComposer.replyTarget {
            if target != nil {
                detailReplyComposer.isExpanded = true
            }
            return
        }
        let sessionGen = detailSessionGeneration
        let previousPostId = detailReplyComposer.replyTarget?.postId ?? 0
        let previousText = detailReplyComposer.text
        replyDraftRestoreTask?.cancel()
        if replyDraftGate.beginTargetTransition(),
           let expectedSession = replyEditingSession,
           case .authenticated = expectedSession {
            let previousKey = DraftRepository.timelineReplyDraftKey(
                timelineId: timelineId,
                postId: previousPostId
            )
            replyDraftHelper.stageForFlush(
                key: previousKey,
                text: previousText,
                expectedSession: expectedSession
            )
            replyDraftPersistTask = replyDraftHelper.flushPending(
                expectedSession: expectedSession,
                currentSession: { [container] in container.sessionState },
                after: replyDraftPersistTask
            )
        }
        detailReplyComposer.replyTarget = target
        detailReplyComposer.text = ""
        if target != nil {
            detailReplyComposer.isExpanded = true
        }
        if container.isAuthenticated {
            restoreReplyDraft(
                timelineId: timelineId,
                postId: target?.postId ?? 0,
                expectedSessionGen: sessionGen
            )
        }
    }

    func handleDetailReplyTextChanged(_ next: String) {
        guard !detailReplyComposer.isSending, let timelineId = detailState.id else { return }
        detailReplyComposer.text = next
        replyDraftGate.markUserEdited()
        guard let session = container.accountSession, session.isAuthenticated else { return }
        replyEditingSession = session.sessionState
        let key = DraftRepository.timelineReplyDraftKey(
            timelineId: timelineId,
            postId: detailReplyComposer.replyTarget?.postId ?? 0
        )
        replyDraftHelper.recordEdit(
            key: key,
            text: next,
            expectedSession: session
        )
    }

    func requestSubmitDetailReply() {
        guard let timelineId = detailState.id,
              detailReplyComposer.canSubmit,
              let expectedSession = container.submissionSession(for: replyEditingSession) else {
            return
        }
        let trimmed = detailReplyComposer.trimmedText
        let replyTarget = detailReplyComposer.replyTarget
        let replyTo = replyTarget?.replyToId ?? 0
        let draftPostId = replyTarget?.postId ?? 0
        let content = TimelineActionFormatting.composeTimelineReplyContent(
            trimmedText: trimmed,
            target: replyTarget
        )
        let draftKey = DraftRepository.timelineReplyDraftKey(timelineId: timelineId, postId: draftPostId)
        pendingReplySubmitPayload = (
            timelineId: timelineId,
            text: content,
            replyTo: replyTo,
            draftKey: draftKey,
            sessionGen: detailSessionGeneration,
            expectedSession: expectedSession
        )
        isDetailReplyTurnstilePresented = true
    }

    func cancelDetailReplyTurnstile() {
        isDetailReplyTurnstilePresented = false
        pendingReplySubmitPayload = nil
    }

    func completeDetailReplyTurnstile(token: String) {
        isDetailReplyTurnstilePresented = false
        guard let payload = pendingReplySubmitPayload else { return }
        pendingReplySubmitPayload = nil
        guard payload.sessionGen == detailSessionGeneration,
              detailState.id == payload.timelineId else {
            return
        }
        submitDetailReply(payload: payload, turnstileToken: token)
    }

    private func submitDetailReply(
        payload: (
            timelineId: Int64,
            text: String,
            replyTo: Int,
            draftKey: String,
            sessionGen: UInt64,
            expectedSession: AccountSession
        ),
        turnstileToken: String
    ) {
        guard !detailReplyComposer.isSending,
              detailSessionGeneration == payload.sessionGen,
              detailState.id == payload.timelineId else {
            return
        }
        detailReplyComposer.isSending = true
        let repo = container.timelineRepository

        Task { [weak self] in
            defer {
                if self?.detailSessionGeneration == payload.sessionGen {
                    self?.detailReplyComposer.isSending = false
                }
            }
            guard let self else { return }
            do {
                let validation = try await self.replyDraftHelper.bindIfNeeded(expectedSession: payload.expectedSession)
                let validatedOwner: DraftOwner
                switch validation {
                case .success(let owner):
                    validatedOwner = owner
                case .failed(let failure):
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                    return
                }
                let outcome = try await repo.reply(
                    id: payload.timelineId,
                    text: payload.text,
                    replyTo: payload.replyTo,
                    turnstileToken: turnstileToken,
                    expectedSession: payload.expectedSession
                )
                switch outcome {
                case .success:
                    await self.replyDraftHelper.discardPostDraft(owner: validatedOwner, key: payload.draftKey)
                    guard self.detailSessionGeneration == payload.sessionGen,
                          self.detailState.id == payload.timelineId else {
                        return
                    }
                    self.detailReplyComposer.resetAfterSubmit()
                    self.replyDraftGate.reset()
                    self.replyEditingSession = nil
                    if payload.replyTo != 0, self.container.isAuthenticated {
                        self.restoreReplyDraft(
                            timelineId: payload.timelineId,
                            postId: 0,
                            expectedSessionGen: payload.sessionGen
                        )
                    }
                    self.loadDetailReplies(id: payload.timelineId, isRefresh: true)
                case .failed(let failure):
                    if failure.mayHaveReachedServer,
                       self.detailSessionGeneration == payload.sessionGen,
                       self.detailState.id == payload.timelineId {
                        self.loadDetailReplies(id: payload.timelineId, isRefresh: true)
                    }
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    func flushDraftsOnDisappear() {
        flushStatusDraftIfNeeded()
        flushReplyDraftIfNeeded()
    }

    // MARK: - Private Observers & Drafts

    private func startObservers() {
        let timelineRepo = container.timelineRepository
        let blockRepo = container.blocklistRepository

        if let userScopeUsername {
            let query = TimelineQuery(mode: .user, username: userScopeUsername)
            friendsFeedTask = Task { [weak self] in
                let stream = timelineRepo.observe(query)
                for await next in stream {
                    guard let self, !Task.isCancelled else { break }
                    self.applyFeedUpdate(next, isGlobal: false)
                }
            }
        } else {
            friendsFeedTask = Task { [weak self] in
                let stream = timelineRepo.observe(TimelineQuery(mode: .friends))
                for await next in stream {
                    guard let self, !Task.isCancelled else { break }
                    self.applyFeedUpdate(next, isGlobal: false)
                }
            }

            globalFeedTask = Task { [weak self] in
                let stream = timelineRepo.observe(TimelineQuery(mode: .all))
                for await next in stream {
                    guard let self, !Task.isCancelled else { break }
                    self.applyFeedUpdate(next, isGlobal: true)
                }
            }

            friendsListTask = Task { [weak self] in
                let stream = self?.container.friendsRepository.changes()
                guard let stream else { return }
                for await next in stream {
                    guard let self, !Task.isCancelled else { break }
                    if self.friendIds != next.ids {
                        self.friendIds = next.ids
                    }
                }
            }
        }

        blocklistTask = Task { [weak self] in
            let stream = blockRepo.current()
            for await next in stream {
                guard let self, !Task.isCancelled else { break }
                if self.blockedUsers != next {
                    self.blockedUsers = next
                }
            }
        }
    }

    private func applyFeedUpdate(_ next: PagedList<TimelineItemBo>, isGlobal: Bool) {
        let isActiveTarget = (userScopeUsername == nil && effectiveFeedScope == .all) == isGlobal
        let previousItems = isGlobal ? globalFeed.items : friendsFeed.items
        let committedDelete: Bool
        if isActiveTarget,
           let pendingId = deletingTargetId,
           previousItems.contains(where: { $0.id == pendingId }),
           !next.items.contains(where: { $0.id == pendingId }) {
            deletingTargetId = nil
            lastDeletedItemId = pendingId
            committedDelete = true
        } else {
            committedDelete = false
        }
        if isGlobal {
            globalFeed = next
        } else {
            friendsFeed = next
        }
        if committedDelete {
            deleteCommitVersion &+= 1
        }
    }

    private func loadDetailReplies(id: Int64, isRefresh: Bool) {
        detailRepliesTask?.cancel()
        detailRepliesGeneration &+= 1
        let gen = detailRepliesGeneration
        if isRefresh, detailRepliesLoad.valueOrNil != nil {
            isRefreshingDetailReplies = true
        } else if detailRepliesLoad.valueOrNil == nil {
            detailRepliesLoad = .pending
        }
        let repo = container.timelineRepository
        detailRepliesTask = Task { [weak self] in
            do {
                let outcome = try await repo.replies(id: id)
                guard let self, !Task.isCancelled, gen == self.detailRepliesGeneration else { return }
                self.isRefreshingDetailReplies = false
                switch outcome {
                case .success(let threads):
                    self.detailRepliesLoad = .ready(threads, fromCache: false)
                case .failed(let failure):
                    if let existing = self.detailRepliesLoad.valueOrNil {
                        self.detailRepliesLoad = .ready(existing, fromCache: true)
                        if failure != .sessionChanged, failure != .notLoggedIn {
                            self.container.failureNotices.post(failure: failure)
                        }
                    } else {
                        self.detailRepliesLoad = .failed(failure)
                    }
                }
            } catch {
                if gen == self?.detailRepliesGeneration {
                    self?.isRefreshingDetailReplies = false
                }
            }
        }
    }

    private func refreshSavedStatusDraftPresence() {
        statusDraftPresenceTask?.cancel()
        statusDraftGeneration &+= 1
        let gen = statusDraftGeneration
        guard let expectedSession = container.accountSession, expectedSession.isAuthenticated else { return }
        let persistToAwait = statusDraftPersistTask
        statusDraftPresenceTask = Task { [weak self] in
            await persistToAwait?.value
            guard let self, !Task.isCancelled else { return }
            guard let owner = try? await self.statusDraftHelper.bindIfNeeded(expectedSession: expectedSession).valueOrNil else { return }
            guard case .success(let loaded) = try? await self.statusDraftHelper.loadPostDraft(owner: owner, key: "") else { return }
            guard !Task.isCancelled,
                  gen == self.statusDraftGeneration,
                  owner.session.sessionState == self.container.sessionState else {
                return
            }
            let saved = loaded?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.hasSavedStatusDraft = !saved.isEmpty
        }
    }

    private func restoreStatusDraft() {
        statusDraftRestoreTask?.cancel()
        statusDraftGeneration &+= 1
        let gen = statusDraftGeneration
        statusDraftGate.reset()
        guard let expectedSession = container.accountSession, expectedSession.isAuthenticated else { return }
        let persistToAwait = statusDraftPersistTask
        statusDraftRestoreTask = Task { [weak self] in
            await persistToAwait?.value
            guard let self, !Task.isCancelled else { return }
            guard let owner = try? await self.statusDraftHelper.bindIfNeeded(expectedSession: expectedSession).valueOrNil else { return }
            guard let result = try? await self.statusDraftHelper.loadPostDraft(owner: owner, key: "") else { return }
            guard !Task.isCancelled,
                  gen == self.statusDraftGeneration,
                  owner.session.sessionState == self.container.sessionState else {
                return
            }
            let failure = self.statusDraftGate.restore(result) { loaded in
                let restored = loaded?.text ?? ""
                self.statusComposerText = restored
                self.hasSavedStatusDraft = !restored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                self.statusEditingSession = owner.session.sessionState
            }
            if let failure {
                self.container.failureNotices.post(failure: failure) { [weak self] in
                    guard let self,
                          self.isStatusComposerPresented,
                          self.statusDraftGeneration == gen,
                          self.container.sessionState == owner.session.sessionState,
                          !self.statusDraftGate.canPersistCurrent else { return }
                    self.restoreStatusDraft()
                }
            }
        }
    }

    private func flushStatusDraftIfNeeded() {
        guard statusDraftGate.canPersistCurrent,
              let expectedSession = statusEditingSession,
              case .authenticated = expectedSession else {
            return
        }
        statusDraftHelper.stageForFlush(
            key: "",
            text: statusComposerText,
            expectedSession: expectedSession
        )
        statusDraftPersistTask = statusDraftHelper.flushPending(
            expectedSession: expectedSession,
            currentSession: { [container] in container.sessionState },
            after: statusDraftPersistTask
        )
    }

    private func restoreReplyDraft(
        timelineId: Int64,
        postId: Int,
        expectedSessionGen: UInt64
    ) {
        replyDraftRestoreTask?.cancel()
        replyDraftGeneration &+= 1
        let gen = replyDraftGeneration
        let key = DraftRepository.timelineReplyDraftKey(timelineId: timelineId, postId: postId)
        guard let expectedSession = container.accountSession, expectedSession.isAuthenticated else { return }
        let persistToAwait = replyDraftPersistTask
        replyDraftRestoreTask = Task { [weak self] in
            await persistToAwait?.value
            guard let self, !Task.isCancelled else { return }
            guard let owner = try? await self.replyDraftHelper.bindIfNeeded(expectedSession: expectedSession).valueOrNil else { return }
            guard let result = try? await self.replyDraftHelper.loadPostDraft(owner: owner, key: key) else { return }
            guard !Task.isCancelled,
                  gen == self.replyDraftGeneration,
                  expectedSessionGen == self.detailSessionGeneration,
                  self.detailState.id == timelineId,
                  (self.detailReplyComposer.replyTarget?.postId ?? 0) == postId,
                  owner.session.sessionState == self.container.sessionState else {
                return
            }
            let failure = self.replyDraftGate.restore(result) { loaded in
                self.detailReplyComposer.text = loaded?.text ?? ""
                self.replyEditingSession = owner.session.sessionState
            }
            if let failure {
                self.container.failureNotices.post(failure: failure) { [weak self] in
                    guard let self,
                          self.detailSessionGeneration == expectedSessionGen,
                          self.detailState.id == timelineId,
                          (self.detailReplyComposer.replyTarget?.postId ?? 0) == postId,
                          self.replyDraftGeneration == gen,
                          self.container.sessionState == owner.session.sessionState,
                          !self.replyDraftGate.canPersistCurrent else { return }
                    self.restoreReplyDraft(timelineId: timelineId, postId: postId, expectedSessionGen: expectedSessionGen)
                }
            }
        }
    }

    private func flushReplyDraftIfNeeded() {
        guard replyDraftGate.canPersistCurrent,
              let timelineId = detailState.id,
              let expectedSession = replyEditingSession,
              case .authenticated = expectedSession else {
            return
        }
        let key = DraftRepository.timelineReplyDraftKey(
            timelineId: timelineId,
            postId: detailReplyComposer.replyTarget?.postId ?? 0
        )
        replyDraftHelper.stageForFlush(
            key: key,
            text: detailReplyComposer.text,
            expectedSession: expectedSession
        )
        replyDraftPersistTask = replyDraftHelper.flushPending(
            expectedSession: expectedSession,
            currentSession: { [container] in container.sessionState },
            after: replyDraftPersistTask
        )
    }
}
