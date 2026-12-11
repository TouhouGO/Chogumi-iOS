import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 话题详情状态模型（作品讨论版与小组话题共用唯一状态机）

@Observable
@MainActor
final class TopicViewModel {
    let topicType: TopicType
    let topicId: Int
    let container: AppContainer

    private(set) var topicLoad: Load<TopicDetailBo> = .pending {
        didSet { refreshReading() }
    }
    private(set) var blockedUsers: BlockedUsers? {
        didSet { refreshReading() }
    }
    private(set) var isRefreshing = false

    var sort: TopicSort = .floor {
        didSet { refreshReading() }
    }
    var opOnly = false {
        didSet { refreshReading() }
    }

    private(set) var reading: FloorReading = FloorReading(firstIsPost: true)
    @ObservationIgnored private var readingCache = FloorReadingCache(firstIsPost: true)

    // MARK: 折叠式回复拇指坞状态（常态收拢，仅右下角单枚回复钮）

    let composerStore = ReaderReplyComposerStore()
    var quoteJumpState = QuoteJumpReturnState()
    var isTurnstilePresented = false

    private struct PendingTopicReplySubmit {
        let submittedRawText: String
        let submittedTarget: ReaderReplyTarget?
        let finalContent: String
        let replyTo: Int
        let draftPostId: Int
        let sessionGen: UInt64
        let expectedSession: AccountSession
    }

    // MARK: 自发楼层编辑与删除状态

    var editingPost: CommentItemBo?
    var editPostText = ""
    private(set) var isSavingEdit = false

    var pendingDeletePost: CommentItemBo?
    private(set) var isDeletingPost = false

    private let reactionCoordinator = CommentReactionCoordinator()
    @ObservationIgnored private let draftHelper: CommentReplyDraftHelper

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var draftRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var draftSaveTask: Task<Void, Never>?
    @ObservationIgnored private var unboundTopicBindTask: Task<Void, Never>?
    @ObservationIgnored private var unboundTopicBindToken: UInt64 = 0
    @ObservationIgnored private var unboundTopicDrafts: [Int: (seq: UInt64, draft: TopicReplyDraft)] = [:]
    @ObservationIgnored private var latestTopicDraftSeq: [Int: UInt64] = [:]
    @ObservationIgnored private var topicDraftEditSeq: UInt64 = 0
    @ObservationIgnored private var unboundTopicSession: SessionState?
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var draftSessionGeneration: UInt64 = 0
    @ObservationIgnored private var composerEditGeneration: UInt64 = 0
    @ObservationIgnored private var editPostGeneration: UInt64 = 0
    @ObservationIgnored private var draftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var draftPersistenceGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var editingSession: SessionState?
    @ObservationIgnored private var pendingReplySubmit: PendingTopicReplySubmit?
    @ObservationIgnored private var cachedDraftTargetQuote: (target: ReaderReplyTarget, quote: String?, excerpt: String)?

    #if DEBUG
    @ObservationIgnored private let isPreviewFixture: Bool
    #endif

    init(topicType: TopicType, topicId: Int, container: AppContainer) {
        self.topicType = topicType
        self.topicId = topicId
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
        #if DEBUG
        self.isPreviewFixture = false
        #endif
    }

    #if DEBUG
    init(
        previewTopicType: TopicType,
        topicId: Int,
        detail: TopicDetailBo,
        container: AppContainer
    ) {
        self.topicType = previewTopicType
        self.topicId = topicId
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
        self.topicLoad = .ready(detail, fromCache: true)
        self.blockedUsers = BlockedUsers.none
        self.isPreviewFixture = true
        refreshReading()
    }
    #endif

    isolated deinit {
        loadTask?.cancel()
        blocklistTask?.cancel()
        draftRestoreTask?.cancel()
        draftSaveTask?.cancel()
        unboundTopicBindTask?.cancel()
    }

    // MARK: - 派生状态

    var surface: CommentSurface {
        .topic(type: topicType, topicId: topicId)
    }

    var allowedReactions: [Int] {
        reactionsOf(surface: surface)
    }

    var mutatingReactionIds: Set<Int> {
        reactionCoordinator.mutatingReactionIds
    }

    var topic: TopicDetailBo? {
        topicLoad.valueOrNil
    }

    var webURL: URL? {
        URL(string: BgmWeb.topicURL(type: topicType, id: topicId))
    }

    var indexTarget: IndexTarget {
        IndexTarget(category: indexCategoryOf(topicType), id: topicId)
    }

    private func refreshReading() {
        let threads = topic?.threads ?? []
        let opCreatorId = topic.flatMap { $0.creatorId > 0 ? $0.creatorId : nil }
        if readingCache.update(
            threads: threads,
            opCreatorId: opCreatorId,
            sort: sort,
            opOnly: opOnly,
            blocked: blockedUsers
        ) {
            reading = readingCache.reading
        }
    }

    var activeDraftPostId: Int {
        composerStore.replyTarget?.postId ?? 0
    }

    // MARK: - 生命周期与会话联动

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        observeBlockedUsers()
        triggerLoad(isRefresh: false)
        if container.isAuthenticated {
            scheduleRestoreDraft()
        }
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        flushDraftsOnDisappear()
        draftSessionGeneration &+= 1
        composerEditGeneration &+= 1
        reactionCoordinator.reset()
        loadTask?.cancel()
        draftRestoreTask?.cancel()
        draftSaveTask?.cancel()
        draftSaveTask = nil
        unboundTopicBindToken &+= 1
        unboundTopicBindTask?.cancel()
        unboundTopicBindTask = nil
        unboundTopicDrafts.removeAll()
        latestTopicDraftSeq.removeAll()
        unboundTopicSession = nil
        draftHelper.resetOwner()
        draftPersistenceGate.reset()
        editPostGeneration &+= 1
        editingSession = container.isAuthenticated ? container.sessionState : nil
        composerStore.reset()
        cachedDraftTargetQuote = nil
        isTurnstilePresented = false
        pendingReplySubmit = nil
        editingPost = nil
        isSavingEdit = false
        editPostText = ""
        pendingDeletePost = nil
        triggerLoad(isRefresh: topicLoad.valueOrNil != nil)
        if container.isAuthenticated {
            scheduleRestoreDraft()
        }
    }

    func triggerLoad(isRefresh: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.loadTopic(isRefresh: isRefresh)
        }
    }

    func reload() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadTask?.cancel()
        let task = Task<Void, Never> { [weak self] in
            await self?.loadTopic(isRefresh: true)
        }
        loadTask = task
        await task.value
    }

    private func loadTopic(isRefresh: Bool) async {
        loadGeneration &+= 1
        let gen = loadGeneration
        let readStartEpoch = reactionCoordinator.reactionMutationEpoch

        if isRefresh, topicLoad.valueOrNil != nil {
            isRefreshing = true
        } else if topicLoad.valueOrNil == nil {
            topicLoad = .pending
        }

        do {
            let outcome = try await container.topicRepository.getTopic(type: topicType, topicId: topicId)
            guard !Task.isCancelled, gen == loadGeneration else { return }
            isRefreshing = false

            switch outcome {
            case .success(let detail):
                let reconciledThreads = reactionCoordinator.reconcile(
                    threads: detail.threads,
                    readStartEpoch: readStartEpoch
                )
                let merged = TopicDetailBo(
                    id: detail.id,
                    title: detail.title,
                    parent: detail.parent,
                    creatorId: detail.creatorId,
                    replyCount: detail.replyCount,
                    createdAtMillis: detail.createdAtMillis,
                    threads: reconciledThreads
                )
                topicLoad = .ready(merged, fromCache: false)
            case .failed(let failure):
                if let existing = topicLoad.valueOrNil {
                    topicLoad = .ready(existing, fromCache: true)
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        container.failureNotices.post(failure: failure) { [weak self] in
                            self?.triggerLoad(isRefresh: true)
                        }
                    }
                } else {
                    topicLoad = .failed(failure)
                }
            }
        } catch {
            if gen == loadGeneration {
                isRefreshing = false
            }
        }
    }

    // MARK: - 贴贴

    func toggleReaction(postId: Int, value: Int?) {
        guard case .ready(let detail, _) = topicLoad,
              let targetItem = detail.threads.findItem(id: postId) else {
            return
        }
        let repo = container.topicRepository
        let type = topicType
        reactionCoordinator.toggle(
            commentId: postId,
            value: value,
            previousReactions: targetItem.reactions,
            container: container,
            applyReactions: { [weak self] nextReactions in
                guard let self, case .ready(let latest, let fromCache) = self.topicLoad else { return }
                let patched = TopicDetailBo(
                    id: latest.id,
                    title: latest.title,
                    parent: latest.parent,
                    creatorId: latest.creatorId,
                    replyCount: latest.replyCount,
                    createdAtMillis: latest.createdAtMillis,
                    threads: latest.threads.withReactions(itemId: postId, reactions: nextReactions)
                )
                self.topicLoad = .ready(patched, fromCache: fromCache)
            },
            performMutation: { actionSession in
                try await repo.setPostReaction(type: type, postId: postId, value: value, expectedSession: actionSession)
            }
        )
    }

    // MARK: - 折叠式回复输入与草稿管理

    func selectReplyTarget(_ target: ReaderReplyTarget?) {
        guard !composerStore.isSending else { return }
        if target == composerStore.replyTarget {
            if target != nil {
                composerStore.isExpanded = true
            }
            return
        }
        let sessionGen = draftSessionGeneration
        let previousDraft = makeCurrentTopicDraft(text: composerStore.text)
        let shouldPersistPrevious = draftPersistenceGate.beginTargetTransition()
        draftRestoreTask?.cancel()
        isTurnstilePresented = false
        pendingReplySubmit = nil
        composerStore.replyTarget = target
        cachedDraftTargetQuote = nil
        if target != nil {
            composerStore.isExpanded = true
        }
        composerStore.text = ""
        composerEditGeneration &+= 1
        let editGen = composerEditGeneration
        if shouldPersistPrevious,
           let expectedSession = editingSession,
           case .authenticated = expectedSession {
            stageOrBufferTopicDraft(
                previousDraft,
                expectedSession: expectedSession,
                scheduleDebounce: false
            )
            draftPersistTask = flushTopicDrafts(
                expectedSession: expectedSession,
                after: draftPersistTask
            )
        }
        let persistToAwait = draftPersistTask
        draftRestoreTask = Task { [weak self] in
            await persistToAwait?.value
            guard !Task.isCancelled, let self,
                  self.draftSessionGeneration == sessionGen,
                  !self.composerStore.isSending else { return }
            await self.restoreDraftForCurrentTarget(
                expectedGeneration: sessionGen,
                expectedEditGeneration: editGen
            )
        }
    }

    func handleDraftTextChanged(_ text: String) {
        guard !composerStore.isSending else { return }
        composerStore.text = text
        composerEditGeneration &+= 1
        draftPersistenceGate.markUserEdited()
        guard container.isAuthenticated else { return }
        let session = container.sessionState
        editingSession = session
        stageOrBufferTopicDraft(
            makeCurrentTopicDraft(text: text),
            expectedSession: session,
            scheduleDebounce: true
        )
    }

    func flushDraftsOnDisappear() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let expectedSession = editingSession
        if draftPersistenceGate.canPersistCurrent,
           let expectedSession,
           case .authenticated = expectedSession {
            stageOrBufferTopicDraft(
                makeCurrentTopicDraft(text: composerStore.text),
                expectedSession: expectedSession,
                scheduleDebounce: false
            )
        }
        draftPersistTask = flushTopicDrafts(
            expectedSession: expectedSession,
            after: draftPersistTask
        )
    }

    func requestSubmitReply() {
        let submittedRawText = composerStore.text
        let trimmed = submittedRawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !composerStore.isSending else { return }

        container.makeLoginGate().run { [weak self] in
            guard let self, !self.composerStore.isSending else { return }
            let currentRawText = self.composerStore.text
            let currentTrimmed = currentRawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !currentTrimmed.isEmpty else { return }
            let submittedTarget = self.composerStore.replyTarget
            let replyTo = submittedTarget?.replyToId ?? 0
            let draftPostId = submittedTarget?.postId ?? 0
            let sessionGen = self.draftSessionGeneration
            guard let expectedSession = self.container.submissionSession(for: self.editingSession) else { return }
            let quoteTarget = submittedTarget.map {
                CommentReplyQuoteTarget(
                    postId: $0.postId,
                    replyToId: $0.replyToId,
                    authorName: $0.authorName,
                    rawQuoteContent: $0.rawQuoteContent
                )
            }
            let finalContent = CommentReplyDraftHelper.composeReplyContent(
                trimmed: currentTrimmed,
                replyTarget: quoteTarget
            )
            self.pendingReplySubmit = PendingTopicReplySubmit(
                submittedRawText: currentRawText,
                submittedTarget: submittedTarget,
                finalContent: finalContent,
                replyTo: replyTo,
                draftPostId: draftPostId,
                sessionGen: sessionGen,
                expectedSession: expectedSession
            )
            self.isTurnstilePresented = true
        }
    }

    func cancelTurnstile() {
        isTurnstilePresented = false
        pendingReplySubmit = nil
    }

    func completeTurnstile(token: String) {
        isTurnstilePresented = false
        guard let payload = pendingReplySubmit else { return }
        pendingReplySubmit = nil
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty,
              !composerStore.isSending,
              payload.sessionGen == draftSessionGeneration else {
            return
        }
        submitReply(payload: payload, turnstileToken: trimmedToken)
    }

    private func submitReply(payload: PendingTopicReplySubmit, turnstileToken: String) {
        composerStore.isSending = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.composerStore.isSending = false }
            do {
                let validation = try await self.draftHelper.bindIfNeeded(
                    expectedSession: payload.expectedSession
                )
                let validatedOwner: DraftOwner
                switch validation {
                case .success(let owner):
                    guard self.draftSessionGeneration == payload.sessionGen else {
                        self.handleWriteFailure(.sessionChanged)
                        return
                    }
                    validatedOwner = owner
                case .failed(let failure):
                    self.handleWriteFailure(failure)
                    return
                }

                let outcome = try await self.container.topicRepository.reply(
                    type: self.topicType,
                    topicId: self.topicId,
                    content: payload.finalContent,
                    replyTo: payload.replyTo,
                    turnstileToken: turnstileToken,
                    expectedSession: payload.expectedSession
                )
                switch outcome {
                case .success:
                    self.topicDraftEditSeq &+= 1
                    self.latestTopicDraftSeq[payload.draftPostId] = self.topicDraftEditSeq
                    self.unboundTopicDrafts.removeValue(forKey: payload.draftPostId)
                    _ = try? await self.container.draftRepository.deleteTopicReplyDraft(
                        owner: validatedOwner,
                        type: self.topicType,
                        topicId: self.topicId,
                        postId: payload.draftPostId
                    )
                    if self.draftSessionGeneration == payload.sessionGen,
                       self.composerStore.text == payload.submittedRawText,
                       self.composerStore.replyTarget == payload.submittedTarget {
                        self.composerStore.resetAfterSubmit()
                        self.cachedDraftTargetQuote = nil
                        self.composerEditGeneration &+= 1
                        self.draftPersistenceGate.reset()
                        if payload.submittedTarget != nil {
                            let restoredEditGen = self.composerEditGeneration
                            let persistToAwait = self.draftPersistTask
                            self.draftRestoreTask?.cancel()
                            self.draftRestoreTask = Task { [weak self] in
                                await persistToAwait?.value
                                guard !Task.isCancelled, let self,
                                      self.draftSessionGeneration == payload.sessionGen,
                                      !self.composerStore.isSending else { return }
                                await self.restoreDraftForCurrentTarget(
                                    expectedGeneration: payload.sessionGen,
                                    expectedEditGeneration: restoredEditGen
                                )
                            }
                        }
                    }
                    await self.loadTopic(isRefresh: true)
                case .failed(let failure):
                    self.handleWriteFailure(failure)
                }
            } catch {
                // 取消时保留草稿
            }
        }
    }

    // MARK: - 编辑与删除自己发出的楼层

    func beginEditingOwnPost(_ item: CommentItemBo) {
        guard !isSavingEdit, !isDeletingPost else { return }
        container.makeLoginGate().run { [weak self] in
            guard let self else { return }
            self.editPostGeneration &+= 1
            self.editingPost = item
            self.editPostText = item.content
        }
    }

    func cancelEditingOwnPost() {
        editPostGeneration &+= 1
        editingPost = nil
        editPostText = ""
        isSavingEdit = false
    }

    func commitEditOwnPost() {
        guard let target = editingPost, !isSavingEdit else { return }
        let trimmed = editPostText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let ownerGen = editPostGeneration
        isSavingEdit = true
        let type = topicType
        let repo = container.topicRepository
        Task { [weak self] in
            guard let self else { return }
            defer {
                if ownerGen == self.editPostGeneration {
                    self.isSavingEdit = false
                }
            }
            do {
                let outcome = try await repo.editPost(type: type, postId: target.id, content: trimmed, expectedSession: actionSession)
                guard self.container.accountSession == actionSession else { return }
                switch outcome {
                case .success:
                    if ownerGen == self.editPostGeneration {
                        self.editingPost = nil
                        self.editPostText = ""
                    }
                    await self.loadTopic(isRefresh: true)
                case .failed(let failure):
                    self.handleWriteFailure(failure)
                }
            } catch {
                // 取消时保留编辑面板
            }
        }
    }

    func confirmDeleteOwnPost() {
        guard let target = pendingDeletePost, !isDeletingPost else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        isDeletingPost = true
        let type = topicType
        let repo = container.topicRepository
        Task { [weak self] in
            guard let self else { return }
            defer { self.isDeletingPost = false }
            do {
                let outcome = try await repo.deletePost(type: type, postId: target.id, expectedSession: actionSession)
                guard self.container.accountSession == actionSession else { return }
                switch outcome {
                case .success:
                    self.pendingDeletePost = nil
                    await self.loadTopic(isRefresh: true)
                case .failed(let failure):
                    self.pendingDeletePost = nil
                    self.handleWriteFailure(failure)
                }
            } catch {
                if self.container.accountSession == actionSession {
                    self.pendingDeletePost = nil
                }
            }
        }
    }

    // MARK: - 内部辅助

    private func handleWriteFailure(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }

    private func observeBlockedUsers() {
        blocklistTask?.cancel()
        let blocklistRepo = container.blocklistRepository
        blocklistTask = Task { [weak self] in
            let stream = blocklistRepo.current()
            for await blocked in stream {
                guard !Task.isCancelled, let self else { break }
                if self.blockedUsers != blocked {
                    self.blockedUsers = blocked
                }
            }
        }
    }

    private func makeCurrentTopicDraft(text: String) -> TopicReplyDraft {
        let target = composerStore.replyTarget
        let quoteText: String?
        let quoteExcerpt: String?
        if let target {
            if let cached = cachedDraftTargetQuote, cached.target == target {
                quoteText = cached.quote
                quoteExcerpt = cached.excerpt
            } else {
                let computedQuote: String? = target.postId != target.replyToId
                    ? quoteOf(author: target.authorName, content: target.rawQuoteContent)
                    : nil
                let computedExcerpt = CommentFloorQuotePresentation.sanitizedExcerpt(
                    from: target.rawQuoteContent,
                    maxLength: 80
                )
                cachedDraftTargetQuote = (target: target, quote: computedQuote, excerpt: computedExcerpt)
                quoteText = computedQuote
                quoteExcerpt = computedExcerpt
            }
        } else {
            quoteText = nil
            quoteExcerpt = nil
        }
        return TopicReplyDraft(
            topicType: topicType,
            topicId: topicId,
            topicTitle: topic?.title ?? "",
            postId: target?.postId ?? 0,
            replyTo: target?.replyToId ?? 0,
            floor: target?.floorLabel,
            quoteAuthor: target?.authorName,
            quoteExcerpt: quoteExcerpt,
            quote: quoteText,
            text: text,
            updatedAtMillis: container.appTime.nowMillis
        )
    }

    private func stageOrBufferTopicDraft(
        _ draft: TopicReplyDraft,
        expectedSession: SessionState,
        scheduleDebounce: Bool
    ) {
        topicDraftEditSeq &+= 1
        let seq = topicDraftEditSeq
        latestTopicDraftSeq[draft.postId] = seq

        if let owner = draftHelper.draftOwner {
            unboundTopicDrafts.removeValue(forKey: draft.postId)
            try? container.draftRepository.stageTopicReplyDraft(owner: owner, draft: draft)
            if scheduleDebounce {
                scheduleDebouncedTopicDraftFlush()
            }
            return
        }

        if let previousSession = unboundTopicSession, previousSession != expectedSession {
            unboundTopicDrafts.removeAll()
            unboundTopicBindToken &+= 1
            unboundTopicBindTask?.cancel()
            unboundTopicBindTask = nil
        }
        unboundTopicSession = expectedSession
        unboundTopicDrafts[draft.postId] = (seq: seq, draft: draft)

        if scheduleDebounce, unboundTopicBindTask == nil {
            let sessionGen = draftSessionGeneration
            unboundTopicBindToken &+= 1
            let token = unboundTopicBindToken
            unboundTopicBindTask = Task { [weak self] in
                guard let self else { return }
                defer {
                    if self.unboundTopicBindToken == token {
                        self.unboundTopicBindTask = nil
                    }
                }
                guard self.container.sessionState == expectedSession,
                      let owner = await self.ensureDraftOwner(expectedGeneration: sessionGen),
                      !Task.isCancelled,
                      self.unboundTopicBindToken == token,
                      owner.session.sessionState == expectedSession,
                      self.container.sessionState == expectedSession,
                      self.unboundTopicSession == expectedSession else {
                    return
                }
                self.promoteUnboundTopicDrafts(owner: owner)
            }
        }
    }

    private func promoteUnboundTopicDrafts(owner: DraftOwner) {
        guard !unboundTopicDrafts.isEmpty else { return }
        let entries = unboundTopicDrafts
        unboundTopicDrafts.removeAll()
        unboundTopicSession = nil
        for (_, entry) in entries {
            try? container.draftRepository.stageTopicReplyDraft(owner: owner, draft: entry.draft)
        }
        scheduleDebouncedTopicDraftFlush()
    }

    private func scheduleDebouncedTopicDraftFlush() {
        draftSaveTask?.cancel()
        let repo = container.draftRepository
        draftSaveTask = Task<Void, Never> {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            _ = try? await repo.flushPending()
        }
    }

    @discardableResult
    private func flushTopicDrafts(
        expectedSession: SessionState?,
        after previousTask: Task<Void, Never>? = nil
    ) -> Task<Void, Never> {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        let pendingUnbound = unboundTopicDrafts
        let targetSession = unboundTopicSession ?? expectedSession
        unboundTopicDrafts.removeAll()
        unboundTopicSession = nil
        let existingOwner = draftHelper.draftOwner
        let repo = container.draftRepository
        let appContainer = container
        return Task<Void, Never> { [weak self] in
            await previousTask?.value
            if !pendingUnbound.isEmpty {
                let ownerForUnbound: DraftOwner?
                if let existingOwner {
                    ownerForUnbound = existingOwner
                } else if let targetSession, appContainer.sessionState != targetSession {
                    ownerForUnbound = nil
                } else if case .success(let bound) = try? await repo.bind() {
                    if let targetSession, bound.session.sessionState != targetSession {
                        ownerForUnbound = nil
                    } else {
                        ownerForUnbound = bound
                    }
                } else {
                    ownerForUnbound = nil
                }
                if let ownerForUnbound {
                    for (postId, entry) in pendingUnbound {
                        if let self, self.latestTopicDraftSeq[postId] != entry.seq {
                            continue
                        }
                        try? repo.stageTopicReplyDraft(owner: ownerForUnbound, draft: entry.draft)
                    }
                }
            }
            _ = try? await repo.flushPending()
        }
    }

    private func scheduleRestoreDraft() {
        let sessionGen = draftSessionGeneration
        let editGen = composerEditGeneration
        draftRestoreTask?.cancel()
        draftRestoreTask = Task { [weak self] in
            await self?.restoreDraftForCurrentTarget(
                expectedGeneration: sessionGen,
                expectedEditGeneration: editGen
            )
        }
    }

    private func ensureDraftOwner(expectedGeneration: UInt64) async -> DraftOwner? {
        guard draftSessionGeneration == expectedGeneration,
              let expectedSession = container.accountSession, expectedSession.isAuthenticated else { return nil }
        guard let outcome = try? await draftHelper.bindIfNeeded(expectedSession: expectedSession),
              case .success(let bound) = outcome,
              draftSessionGeneration == expectedGeneration,
              bound.session.sessionState == container.sessionState else {
            return nil
        }
        if !unboundTopicDrafts.isEmpty {
            if unboundTopicSession == bound.session.sessionState {
                promoteUnboundTopicDrafts(owner: bound)
            } else {
                unboundTopicDrafts.removeAll()
                unboundTopicSession = nil
            }
        }
        return bound
    }

    private func restoreDraftForCurrentTarget(
        expectedGeneration: UInt64,
        expectedEditGeneration: UInt64
    ) async {
        let targetPostId = activeDraftPostId
        guard let owner = await ensureDraftOwner(expectedGeneration: expectedGeneration),
              draftSessionGeneration == expectedGeneration,
              composerEditGeneration == expectedEditGeneration else {
            return
        }
        if let outcome = try? await container.draftRepository.getTopicReplyDraft(
            owner: owner,
            type: topicType,
            topicId: topicId,
            postId: targetPostId
        ),
           case .success(let loaded) = outcome,
           draftSessionGeneration == expectedGeneration,
           composerEditGeneration == expectedEditGeneration,
           activeDraftPostId == targetPostId,
           owner.session.sessionState == container.sessionState {
            composerStore.text = loaded?.text ?? ""
            draftPersistenceGate.markRestored()
            editingSession = owner.session.sessionState
        }
    }
}
