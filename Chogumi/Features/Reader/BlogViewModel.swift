import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 日志长评状态模型（无贴贴、独立关联作品轨道、字号切换与折叠回复坞）

@Observable
@MainActor
final class BlogViewModel {
    let blogId: Int
    let container: AppContainer

    private(set) var detailsLoad: Load<BlogDetailsBo> = .pending
    private(set) var subjectsLoad: Load<[TopicSubjectBo]> = .pending
    private(set) var commentsLoad: Load<[CommentThreadBo]> = .pending
    private(set) var blockedUsers: BlockedUsers?
    private(set) var isRefreshing = false

    var sort: TopicSort = .floor
    var authorOnly = false

    var composerState = ReaderReplyComposerState()
    var quoteJumpState = QuoteJumpReturnState()
    var isTurnstilePresented = false

    private struct PendingBlogReplySubmit {
        let submittedRawText: String
        let submittedTarget: ReaderReplyTarget?
        let finalContent: String
        let replyTo: Int
        let draftKey: String
        let sessionGen: UInt64
        let expectedSession: AccountSession
    }

    @ObservationIgnored private let draftHelper: CommentReplyDraftHelper
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var draftRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var draftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var commentsLoadGeneration: UInt64 = 0
    @ObservationIgnored private var draftSessionGeneration: UInt64 = 0
    @ObservationIgnored private var composerEditGeneration: UInt64 = 0
    @ObservationIgnored private var draftPersistenceGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var editingSession: SessionState?
    @ObservationIgnored private var pendingReplySubmit: PendingBlogReplySubmit?

    #if DEBUG
    @ObservationIgnored private let isPreviewFixture: Bool
    #endif

    init(blogId: Int, container: AppContainer) {
        self.blogId = blogId
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
        #if DEBUG
        self.isPreviewFixture = false
        #endif
    }

    #if DEBUG
    init(
        previewBlogId: Int,
        details: BlogDetailsBo,
        subjects: [TopicSubjectBo] = [],
        comments: [CommentThreadBo] = [],
        container: AppContainer
    ) {
        self.blogId = previewBlogId
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
        self.detailsLoad = .ready(details, fromCache: true)
        self.subjectsLoad = .ready(subjects, fromCache: true)
        self.commentsLoad = .ready(comments, fromCache: true)
        self.blockedUsers = BlockedUsers.none
        self.isPreviewFixture = true
    }
    #endif

    isolated deinit {
        loadTask?.cancel()
        blocklistTask?.cancel()
        draftRestoreTask?.cancel()
    }

    // MARK: - 派生状态

    var surface: CommentSurface {
        .blog(blogId: blogId)
    }

    var details: BlogDetailsBo? {
        detailsLoad.valueOrNil
    }

    var relatedSubjects: [TopicSubjectBo] {
        subjectsLoad.valueOrNil ?? []
    }

    var webURL: URL? {
        URL(string: BgmWeb.blogURL(id: blogId))
    }

    var indexTarget: IndexTarget {
        IndexTarget(category: .blog, id: blogId)
    }

    var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

    var activeReplyDraftKey: String {
        CommentRepository.draftKey(
            box: .blog(blogId: blogId),
            postId: composerState.replyTarget?.postId ?? 0
        )
    }

    var reading: FloorReading {
        let threads = commentsLoad.valueOrNil ?? []
        let quotablePosts = threads.flatMap { thread in
            ([thread.anchor] + thread.replies).map { item in
                QuotablePost(
                    id: item.id,
                    threadId: thread.anchor.id,
                    author: userDisplayNameOf(
                        username: item.creatorUsername,
                        nickname: item.creatorNickname,
                        uid: item.creatorId
                    ),
                    content: item.content
                )
            }
        }
        let authorId = details?.author?.id
        return FloorReading(
            threads: threads,
            allQuoteTargets: resolveQuoteTargets(quotablePosts),
            opCreatorId: (authorId ?? 0) > 0 ? authorId : nil,
            firstIsPost: false,
            sort: sort,
            opOnly: authorOnly,
            blocked: blockedUsers
        )
    }

    // MARK: - 生命周期与并发加载

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        observeBlockedUsers()
        triggerLoadAll(isRefresh: false)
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
        commentsLoadGeneration &+= 1
        draftSessionGeneration &+= 1
        composerEditGeneration &+= 1
        loadTask?.cancel()
        draftRestoreTask?.cancel()
        draftHelper.resetOwner()
        draftPersistenceGate.reset()
        editingSession = container.isAuthenticated ? container.sessionState : nil
        composerState = ReaderReplyComposerState()
        isTurnstilePresented = false
        pendingReplySubmit = nil
        triggerLoadAll(isRefresh: detailsLoad.valueOrNil != nil)
        if container.isAuthenticated {
            scheduleRestoreDraft()
        }
    }

    func triggerLoadAll(isRefresh: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.loadAll(isRefresh: isRefresh)
        }
    }

    func reload() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadTask?.cancel()
        let task = Task<Void, Never> { [weak self] in
            await self?.loadAll(isRefresh: true)
        }
        loadTask = task
        await task.value
    }

    func cycleReadingTextSize() {
        let next = BlogReadingPresentation.nextTextSize(after: readingTextSize)
        selectReadingTextSize(next)
    }

    func selectReadingTextSize(_ size: ReadingTextSize) {
        guard size != readingTextSize else { return }
        container.selectReadingTextSize(size)
    }

    private func loadAll(isRefresh: Bool) async {
        loadGeneration &+= 1
        commentsLoadGeneration &+= 1
        let gen = loadGeneration
        let commentsGen = commentsLoadGeneration

        if isRefresh, detailsLoad.valueOrNil != nil {
            isRefreshing = true
        } else {
            if detailsLoad.valueOrNil == nil { detailsLoad = .pending }
            if subjectsLoad.valueOrNil == nil { subjectsLoad = .pending }
            if commentsLoad.valueOrNil == nil { commentsLoad = .pending }
        }

        let repo = container.userRepository
        let entryId = blogId

        async let detailsOutcome = try? repo.getBlogDetails(entryId: entryId)
        async let subjectsOutcome = try? repo.getBlogSubjects(entryId: entryId)
        async let commentsOutcome = try? repo.getBlogComments(entryId: entryId)

        let (detailsResult, subjectsResult, commentsResult) = await (detailsOutcome, subjectsOutcome, commentsOutcome)
        guard !Task.isCancelled, gen == loadGeneration else { return }
        isRefreshing = false

        if let detailsResult {
            switch detailsResult {
            case .success(let value):
                detailsLoad = .ready(value, fromCache: false)
            case .failed(let failure):
                if let existing = detailsLoad.valueOrNil {
                    detailsLoad = .ready(existing, fromCache: true)
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        container.failureNotices.post(failure: failure) { [weak self] in
                            self?.triggerLoadAll(isRefresh: true)
                        }
                    }
                } else {
                    detailsLoad = .failed(failure)
                }
            }
        }

        if let subjectsResult {
            switch subjectsResult {
            case .success(let list):
                subjectsLoad = .ready(list, fromCache: false)
            case .failed(let failure):
                if let existing = subjectsLoad.valueOrNil {
                    subjectsLoad = .ready(existing, fromCache: true)
                } else {
                    subjectsLoad = .failed(failure)
                }
            }
        }

        if let commentsResult, commentsGen == commentsLoadGeneration {
            switch commentsResult {
            case .success(let threads):
                commentsLoad = .ready(threads, fromCache: false)
            case .failed(let failure):
                if let existing = commentsLoad.valueOrNil {
                    commentsLoad = .ready(existing, fromCache: true)
                } else {
                    commentsLoad = .failed(failure)
                }
            }
        }
    }

    func refreshCommentsOnly() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        commentsLoadGeneration &+= 1
        let commentsGen = commentsLoadGeneration
        do {
            let outcome = try await container.userRepository.getBlogComments(entryId: blogId)
            guard !Task.isCancelled, commentsGen == commentsLoadGeneration else { return }
            switch outcome {
            case .success(let threads):
                commentsLoad = .ready(threads, fromCache: false)
            case .failed(let failure):
                if failure != .sessionChanged, failure != .notLoggedIn {
                    container.failureNotices.post(failure: failure)
                }
            }
        } catch {
            return
        }
    }

    // MARK: - 折叠式回复输入与草稿管理

    func selectReplyTarget(_ target: ReaderReplyTarget?) {
        guard !composerState.isSending else { return }
        if target == composerState.replyTarget {
            if target != nil {
                composerState.isExpanded = true
            }
            return
        }
        let sessionGen = draftSessionGeneration
        let previousKey = activeReplyDraftKey
        let previousText = composerState.text
        let shouldPersistPrevious = draftPersistenceGate.beginTargetTransition()
        draftRestoreTask?.cancel()
        isTurnstilePresented = false
        pendingReplySubmit = nil
        composerState.replyTarget = target
        if target != nil {
            composerState.isExpanded = true
        }
        composerState.text = ""
        composerEditGeneration &+= 1
        let editGen = composerEditGeneration
        if shouldPersistPrevious,
           let expectedSession = editingSession,
           case .authenticated = expectedSession {
            draftHelper.stageForFlush(
                key: previousKey,
                text: previousText,
                expectedSession: expectedSession
            )
            draftPersistTask = draftHelper.flushPending(
                expectedSession: expectedSession,
                currentSession: { [container] in container.sessionState },
                after: draftPersistTask
            )
        }
        let persistToAwait = draftPersistTask
        draftRestoreTask = Task { [weak self] in
            await persistToAwait?.value
            guard !Task.isCancelled, let self,
                  self.draftSessionGeneration == sessionGen,
                  !self.composerState.isSending else { return }
            await self.restoreDraftForCurrentTarget(
                expectedGeneration: sessionGen,
                expectedEditGeneration: editGen
            )
        }
    }

    func handleDraftTextChanged(_ text: String) {
        guard !composerState.isSending else { return }
        composerState.text = text
        composerEditGeneration &+= 1
        draftPersistenceGate.markUserEdited()
        guard let session = container.accountSession, session.isAuthenticated else { return }
        editingSession = session.sessionState
        draftHelper.recordEdit(
            key: activeReplyDraftKey,
            text: text,
            expectedSession: session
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
            draftHelper.stageForFlush(
                key: activeReplyDraftKey,
                text: composerState.text,
                expectedSession: expectedSession
            )
        }
        draftPersistTask = draftHelper.flushPending(
            expectedSession: expectedSession,
            currentSession: { [container] in container.sessionState },
            after: draftPersistTask
        )
    }

    func requestSubmitReply() {
        let submittedRawText = composerState.text
        let trimmed = submittedRawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !composerState.isSending else { return }

        container.makeLoginGate().run { [weak self] in
            guard let self, !self.composerState.isSending else { return }
            let currentRawText = self.composerState.text
            let currentTrimmed = currentRawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !currentTrimmed.isEmpty else { return }
            let submittedTarget = self.composerState.replyTarget
            let replyTo = submittedTarget?.replyToId ?? 0
            let draftKey = self.activeReplyDraftKey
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
            self.pendingReplySubmit = PendingBlogReplySubmit(
                submittedRawText: currentRawText,
                submittedTarget: submittedTarget,
                finalContent: finalContent,
                replyTo: replyTo,
                draftKey: draftKey,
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
              !composerState.isSending,
              payload.sessionGen == draftSessionGeneration else {
            return
        }
        submitReply(payload: payload, turnstileToken: trimmedToken)
    }

    private func submitReply(payload: PendingBlogReplySubmit, turnstileToken: String) {
        composerState.isSending = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.composerState.isSending = false }
            do {
                let validation = try await self.draftHelper.bindIfNeeded(
                    expectedSession: payload.expectedSession
                )
                let validatedOwner: DraftOwner
                switch validation {
                case .success(let owner):
                    guard self.draftSessionGeneration == payload.sessionGen else {
                        self.handleReplyFailure(.sessionChanged)
                        return
                    }
                    validatedOwner = owner
                case .failed(let failure):
                    self.handleReplyFailure(failure)
                    return
                }

                let outcome = try await self.container.commentRepository.reply(
                    box: .blog(blogId: self.blogId),
                    content: payload.finalContent,
                    replyTo: payload.replyTo,
                    turnstileToken: turnstileToken,
                    expectedSession: payload.expectedSession
                )
                switch outcome {
                case .success:
                    await self.draftHelper.discardPostDraft(owner: validatedOwner, key: payload.draftKey)
                    if self.draftSessionGeneration == payload.sessionGen,
                       self.composerState.text == payload.submittedRawText,
                       self.composerState.replyTarget == payload.submittedTarget {
                        self.composerState.resetAfterSubmit()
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
                                      !self.composerState.isSending else { return }
                                await self.restoreDraftForCurrentTarget(
                                    expectedGeneration: payload.sessionGen,
                                    expectedEditGeneration: restoredEditGen
                                )
                            }
                        }
                    }
                    await self.refreshCommentsOnly()
                case .failed(let failure):
                    self.handleReplyFailure(failure)
                }
            } catch {
                // 取消时保留草稿
            }
        }
    }

    // MARK: - 内部辅助

    private func handleReplyFailure(_ failure: Failure) {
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
        return bound
    }

    private func restoreDraftForCurrentTarget(
        expectedGeneration: UInt64,
        expectedEditGeneration: UInt64
    ) async {
        let keySnapshot = activeReplyDraftKey
        guard let owner = await ensureDraftOwner(expectedGeneration: expectedGeneration),
              draftSessionGeneration == expectedGeneration,
              composerEditGeneration == expectedEditGeneration else {
            return
        }
        if let outcome = try? await draftHelper.loadPostDraft(owner: owner, key: keySnapshot),
           case .success(let loaded) = outcome,
           draftSessionGeneration == expectedGeneration,
           composerEditGeneration == expectedEditGeneration,
           activeReplyDraftKey == keySnapshot,
           owner.session.sessionState == container.sessionState {
            composerState.text = loaded?.text ?? ""
            draftPersistenceGate.markRestored()
            editingSession = owner.session.sessionState
        }
    }
}
