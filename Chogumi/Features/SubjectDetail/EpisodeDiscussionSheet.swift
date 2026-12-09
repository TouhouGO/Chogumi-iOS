import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation
import SwiftUI

// MARK: - 单集讨论共享状态模型（半屏弹窗与 .episode(id:focusPostId:) 深链页共用唯一楼层与回复真源）

@Observable
@MainActor
final class EpisodeDiscussionModel {
    let episodeId: Int
    let container: AppContainer

    private(set) var episode: EpisodeBo?
    private(set) var parentSubject: TopicSubjectBo?
    private(set) var headerLoad: Load<EpisodeBo>
    private(set) var threadsLoad: Load<[CommentThreadBo]> = .pending
    private(set) var blockedUsers: BlockedUsers?
    var sort: TopicSort = .floor

    var composerState = ReaderReplyComposerState()
    var quoteJumpState = QuoteJumpReturnState()
    var isTurnstilePresented = false

    private struct PendingEpisodeReplySubmit {
        let submittedRawText: String
        let submittedTarget: ReaderReplyTarget?
        let finalContent: String
        let replyTo: Int
        let draftKey: String
        let sessionGen: UInt64
        let expectedSession: AccountSession
    }

    var composerText: String {
        get { composerState.text }
        set { composerState.text = newValue }
    }

    var replyTarget: ReaderReplyTarget? {
        get { composerState.replyTarget }
        set { composerState.replyTarget = newValue }
    }

    var isSendingReply: Bool {
        composerState.isSending
    }

    private let reactionCoordinator = CommentReactionCoordinator()
    @ObservationIgnored private let draftHelper: CommentReplyDraftHelper

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasLoadedCommentsOnce = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var draftTask: Task<Void, Never>?
    @ObservationIgnored private var commentsLoadGeneration: UInt64 = 0
    @ObservationIgnored private var draftSessionGeneration: UInt64 = 0
    @ObservationIgnored private var composerEditGeneration: UInt64 = 0
    @ObservationIgnored private var draftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var draftPersistenceGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var editingSession: SessionState?
    @ObservationIgnored private var pendingReplySubmit: PendingEpisodeReplySubmit?

    init(
        episodeId: Int,
        initialEpisode: EpisodeBo? = nil,
        initialSubject: TopicSubjectBo? = nil,
        container: AppContainer
    ) {
        self.episodeId = episodeId
        self.episode = initialEpisode
        self.parentSubject = initialSubject
        self.headerLoad = initialEpisode.map { .ready($0, fromCache: true) } ?? .pending
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
    }

    isolated deinit {
        loadTask?.cancel()
        blocklistTask?.cancel()
        draftTask?.cancel()
    }

    var mutatingReactionIds: Set<Int> {
        reactionCoordinator.mutatingReactionIds
    }

    var isCommunityEnabled: Bool {
        container.resolvedFeatures.community
    }

    var reading: FloorReading {
        guard isCommunityEnabled else {
            return FloorReading(
                threads: [],
                firstIsPost: false,
                sort: sort,
                opOnly: false,
                blocked: blockedUsers
            )
        }
        let threads = threadsLoad.valueOrNil ?? []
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
        return FloorReading(
            threads: threads,
            allQuoteTargets: resolveQuoteTargets(quotablePosts),
            firstIsPost: false,
            sort: sort,
            opOnly: false,
            blocked: blockedUsers
        )
    }

    var activeReplyDraftKey: String {
        CommentRepository.draftKey(
            box: .episode(episodeId: episodeId),
            postId: replyTarget?.postId ?? 0
        )
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        observeBlockedUsers()
        triggerReloadAll()
        if isCommunityEnabled, container.isAuthenticated {
            let sessionGen = draftSessionGeneration
            let editGen = composerEditGeneration
            draftTask?.cancel()
            draftTask = Task { [weak self] in
                await self?.restoreDraftForCurrentTarget(
                    expectedGeneration: sessionGen,
                    expectedEditGeneration: editGen
                )
            }
        }
    }

    func syncCommunityVisibility(isEnabled: Bool) {
        guard hasStarted else { return }
        if isEnabled {
            if !hasLoadedCommentsOnce {
                hasLoadedCommentsOnce = true
                Task { [weak self] in
                    await self?.refreshCommentsOnly()
                }
            }
            if container.isAuthenticated {
                let sessionGen = draftSessionGeneration
                let editGen = composerEditGeneration
                draftTask?.cancel()
                draftTask = Task { [weak self] in
                    await self?.restoreDraftForCurrentTarget(
                        expectedGeneration: sessionGen,
                        expectedEditGeneration: editGen
                    )
                }
            }
        } else {
            flushDraftsOnDisappear()
            hasLoadedCommentsOnce = false
            commentsLoadGeneration &+= 1
            composerEditGeneration &+= 1
            draftTask?.cancel()
            reactionCoordinator.reset()
            draftPersistenceGate.reset()
            composerState = ReaderReplyComposerState()
            isTurnstilePresented = false
            pendingReplySubmit = nil
            threadsLoad = .pending
        }
    }

    func handleSessionChange() {
        guard hasStarted else { return }
        flushDraftsOnDisappear()

        draftSessionGeneration &+= 1
        composerEditGeneration &+= 1
        reactionCoordinator.reset()
        loadTask?.cancel()
        let sessionGen = draftSessionGeneration
        let editGen = composerEditGeneration
        draftTask?.cancel()
        draftHelper.resetOwner()
        draftPersistenceGate.reset()
        editingSession = container.isAuthenticated ? container.sessionState : nil
        composerState = ReaderReplyComposerState()
        isTurnstilePresented = false
        pendingReplySubmit = nil

        if isCommunityEnabled {
            Task { [weak self] in
                await self?.refreshCommentsOnly()
            }

            if container.isAuthenticated {
                draftTask = Task { [weak self] in
                    await self?.restoreDraftForCurrentTarget(
                        expectedGeneration: sessionGen,
                        expectedEditGeneration: editGen
                    )
                }
            }
        }
    }

    func triggerReloadAll() {
        Task { [weak self] in
            await self?.reloadAll()
        }
    }

    func reloadAll() async {
        loadTask?.cancel()
        let shouldLoadComments = isCommunityEnabled
        if shouldLoadComments {
            hasLoadedCommentsOnce = true
        }
        commentsLoadGeneration &+= 1
        let loadGen = commentsLoadGeneration
        let readStartEpoch = reactionCoordinator.reactionMutationEpoch
        let task = Task { [weak self] in
            guard let self else { return }
            let repo = self.container.subjectCommunityRepository

            if self.episode == nil {
                self.headerLoad = .pending
            }
            if shouldLoadComments, self.threadsLoad.valueOrNil == nil {
                self.threadsLoad = .pending
            }

            async let headerOutcome = outcomeOf { try await repo.getEpisode(episodeId: self.episodeId) }
            async let commentsOutcome: Outcome<[CommentThreadBo]>? = shouldLoadComments
                ? outcomeOf { try await repo.getEpisodeComments(episodeId: self.episodeId) }
                : nil

            let headerResult = try? await headerOutcome
            let commentsResult = try? await commentsOutcome
            guard !Task.isCancelled else { return }

            if let headerResult {
                switch headerResult {
                case .success(let threadBo):
                    self.episode = threadBo.episode
                    if let subj = threadBo.subject {
                        self.parentSubject = subj
                    }
                    self.headerLoad = .ready(threadBo.episode, fromCache: false)
                case .failed(let failure):
                    if self.episode == nil {
                        self.headerLoad = .failed(failure)
                    }
                }
            }

            guard shouldLoadComments,
                  self.isCommunityEnabled,
                  self.commentsLoadGeneration == loadGen else {
                return
            }
            if let commentsResult {
                switch commentsResult {
                case .success(let threads):
                    let reconciled = self.reactionCoordinator.reconcile(
                        threads: threads,
                        readStartEpoch: readStartEpoch
                    )
                    self.threadsLoad = .ready(reconciled, fromCache: false)
                case .failed(let failure):
                    if let existing = self.threadsLoad.valueOrNil {
                        self.threadsLoad = .ready(existing, fromCache: true)
                        self.container.failureNotices.post(failure: failure)
                    } else {
                        self.threadsLoad = .failed(failure)
                    }
                }
            }
        }
        loadTask = task
        await task.value
    }

    func refreshCommentsOnly() async {
        guard isCommunityEnabled else { return }
        hasLoadedCommentsOnce = true
        commentsLoadGeneration &+= 1
        let loadGen = commentsLoadGeneration
        let readStartEpoch = reactionCoordinator.reactionMutationEpoch
        do {
            let threads = try await container.subjectCommunityRepository.getEpisodeComments(episodeId: episodeId)
            guard isCommunityEnabled, commentsLoadGeneration == loadGen else { return }
            let reconciled = reactionCoordinator.reconcile(
                threads: threads,
                readStartEpoch: readStartEpoch
            )
            threadsLoad = .ready(reconciled, fromCache: false)
        } catch is CancellationError {
            return
        } catch {
            guard isCommunityEnabled, commentsLoadGeneration == loadGen else { return }
            if let failure = try? classifyFailure(error) {
                container.failureNotices.post(failure: failure)
            }
        }
    }

    func selectReplyTarget(_ target: ReaderReplyTarget?) {
        guard isCommunityEnabled, !composerState.isSending else { return }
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
        draftTask?.cancel()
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
        draftTask = Task { [weak self] in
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
        guard isCommunityEnabled, !composerState.isSending else { return }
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
        guard isCommunityEnabled, !trimmed.isEmpty, !composerState.isSending else { return }

        container.makeLoginGate().run { [weak self] in
            guard let self, self.isCommunityEnabled, !self.composerState.isSending else { return }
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
            self.pendingReplySubmit = PendingEpisodeReplySubmit(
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
        guard isCommunityEnabled,
              !trimmedToken.isEmpty,
              !composerState.isSending,
              payload.sessionGen == draftSessionGeneration else {
            return
        }
        submitReply(payload: payload, turnstileToken: trimmedToken)
    }

    private func submitReply(payload: PendingEpisodeReplySubmit, turnstileToken: String) {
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
                    box: .episode(episodeId: self.episodeId),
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
                            self.draftTask?.cancel()
                            self.draftTask = Task { [weak self] in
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

    private func handleReplyFailure(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }

    func toggleReaction(commentId: Int, value: Int?) {
        guard isCommunityEnabled,
              case .ready(let currentThreads, _) = threadsLoad,
              let targetItem = currentThreads.findItem(id: commentId) else {
            return
        }
        let repo = container.subjectCommunityRepository
        reactionCoordinator.toggle(
            commentId: commentId,
            value: value,
            previousReactions: targetItem.reactions,
            container: container,
            applyReactions: { [weak self] nextReactions in
                guard let self, case .ready(let latest, let latestFromCache) = self.threadsLoad else { return }
                self.threadsLoad = .ready(
                    latest.withReactions(itemId: commentId, reactions: nextReactions),
                    fromCache: latestFromCache
                )
            },
            performMutation: { actionSession in
                try await repo.setEpisodeCommentReaction(
                    commentId: commentId,
                    value: value,
                    expectedSession: actionSession
                )
            }
        )
    }

    private func observeBlockedUsers() {
        blocklistTask?.cancel()
        let blocklistRepo = container.blocklistRepository
        blocklistTask = Task { [weak self] in
            let stream = blocklistRepo.current()
            for await blocked in stream {
                guard !Task.isCancelled, let self else { break }
                self.blockedUsers = blocked
            }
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
            if draftSessionGeneration == expectedGeneration,
               composerEditGeneration == expectedEditGeneration {
                composerText = ""
            }
            return
        }
        if let outcome = try? await draftHelper.loadPostDraft(owner: owner, key: keySnapshot),
           case .success(let loaded) = outcome,
           draftSessionGeneration == expectedGeneration,
           composerEditGeneration == expectedEditGeneration,
           activeReplyDraftKey == keySnapshot,
           owner.session.sessionState == container.sessionState {
            composerText = loaded?.text ?? ""
            draftPersistenceGate.markRestored()
            editingSession = owner.session.sessionState
        } else if draftSessionGeneration == expectedGeneration,
                  composerEditGeneration == expectedEditGeneration,
                  activeReplyDraftKey == keySnapshot,
                  owner.session.sessionState == container.sessionState {
            composerText = ""
        }
    }
}

// MARK: - 共享单集讨论楼层流与头部组件

struct EpisodeThreadContentView: View {
    @Bindable var model: EpisodeDiscussionModel
    let focusPostId: Int?
    let container: AppContainer
    let navigation: SubjectNavigationActions
    var titleTuck: ChogumiScrollTuckModel? = nil
    var onOpenParentSubject: (@MainActor (Int) -> Void)? = nil

    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    @State private var didScrollToFocusPost = false
    @State private var floorExpansionStore = CommentFloorExpansionStore()
    @State private var summaryCardCollapseThreshold: CGFloat = ReaderLayoutMetrics.indexMastheadCollapseThreshold
    @State private var lastScrollOffsetY: CGFloat = 0

    init(
        model: EpisodeDiscussionModel,
        focusPostId: Int?,
        container: AppContainer,
        navigation: SubjectNavigationActions,
        titleTuck: ChogumiScrollTuckModel? = nil,
        onOpenParentSubject: (@MainActor (Int) -> Void)? = nil
    ) {
        self.model = model
        self.focusPostId = focusPostId
        self.container = container
        self.navigation = navigation
        self.titleTuck = titleTuck
        self.onOpenParentSubject = onOpenParentSubject
        self._moderationController = State(initialValue: CommentModerationController(container: container))
    }

    var body: some View {
        let reading = model.reading
        let activeHighlightPostId = model.quoteJumpState.highlightedPostId ?? focusPostId

        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                    if let episode = model.episode {
                        episodeSummaryCard(episode)
                    }

                    if model.isCommunityEnabled {
                        switch model.threadsLoad {
                        case .pending:
                            ChogumiCommentFloorSkeletonListView(count: 4)

                        case .failed(let failure):
                            SectionFailureView(failure: failure) {
                                model.triggerReloadAll()
                            }

                        case .ready:
                            if model.blockedUsers == nil {
                                ChogumiCommentFloorSkeletonListView(count: 4)
                            } else if reading.floors.isEmpty {
                                EmptyWireframeView(
                                    style: .list,
                                    title: "暂无单集讨论",
                                    message: "轻点右下角按钮，写下对本集的第一条感想吧。"
                                )
                                .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                            } else {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(Array(reading.floors.enumerated()), id: \.element.thread.anchor.id) { index, floor in
                                        if index > 0 {
                                            ChogumiCommentFloorDivider()
                                        }

                                        ChogumiCommentFloorView(
                                            thread: floor.thread,
                                            contentKeyPrefix: "ep",
                                            floorNumber: floor.number,
                                            highlightedPostId: activeHighlightPostId,
                                            allowedReactions: commonReactions,
                                            mutatingReactionIds: model.mutatingReactionIds,
                                            isReplyDisabled: model.isSendingReply,
                                            quoteTargets: reading.quoteTargets,
                                            onQuoteTapWithOrigin: { targetPostId, originPostId, originFloor in
                                                model.quoteJumpState.jump(
                                                    from: originPostId,
                                                    originFloorLabel: originFloor,
                                                    to: targetPostId
                                                )
                                                jumpToPost(targetPostId, proxy: proxy, reading: reading)
                                            },
                                            expansionStore: floorExpansionStore,
                                            container: container,
                                            onOpenUser: navigation.onOpenUser,
                                            onRoute: { route in
                                                navigation.dispatch(route)
                                            },
                                            onOpenExternalURL: navigation.onOpenExternalURL,
                                            onReply: { item in
                                                let author = userDisplayNameOf(
                                                    username: item.creatorUsername,
                                                    nickname: item.creatorNickname,
                                                    uid: item.creatorId
                                                )
                                                model.selectReplyTarget(
                                                    ReaderReplyTarget(
                                                        postId: item.id,
                                                        replyToId: floor.thread.anchor.id,
                                                        floorLabel: "#\(String(floor.number))",
                                                        authorName: author,
                                                        rawQuoteContent: item.content
                                                    )
                                                )
                                            },
                                            onToggleReaction: { itemId, value in
                                                model.toggleReaction(commentId: itemId, value: value)
                                            },
                                            onShowReactionUsers: { commentId, value in
                                                reactionUsersState.open(commentId: commentId, value: value)
                                            },
                                            webURL: { item in
                                                BgmWeb.floorURL(
                                                    surface: .episode(episodeId: model.episodeId),
                                                    postId: item.id,
                                                    isPost: false
                                                ).flatMap(URL.init(string:))
                                            },
                                            surface: .episode(episodeId: model.episodeId),
                                            onModerate: { action in
                                                moderationController.perform(action)
                                            }
                                        )
                                        .id(floor.thread.anchor.id)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
                .coordinateSpace(.named("episode-scroll-content"))
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offsetY in
                lastScrollOffsetY = offsetY
                titleTuck?.update(
                    progress: ChogumiScrollTuckTitleMetrics.progress(
                        scrollOffsetY: offsetY,
                        threshold: summaryCardCollapseThreshold
                    )
                )
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.isCommunityEnabled {
                    ChogumiReplyThumbDock(
                        isExpanded: $model.composerState.isExpanded,
                        text: Binding(
                            get: { model.composerState.text },
                            set: { model.handleDraftTextChanged($0) }
                        ),
                        replyTarget: model.composerState.replyTarget,
                        placeholder: "参与单集讨论…支持 BBCode 与 Bangumi 表情",
                        navigationTitle: "单集讨论",
                        pollPalette: commonReactions,
                        isSending: model.composerState.isSending,
                        jumpReturnTitle: model.quoteJumpState.returnPillTitle,
                        container: container,
                        onClearReplyTarget: {
                            model.selectReplyTarget(nil)
                        },
                        onSubmit: {
                            model.requestSubmitReply()
                        },
                        onJumpReturn: {
                            guard let originId = model.quoteJumpState.consumeReturn() else { return }
                            jumpToPost(originId, proxy: proxy, reading: reading)
                        },
                        isTurnstilePresented: $model.isTurnstilePresented,
                        onTurnstileVerified: { token in
                            model.completeTurnstile(token: token)
                        },
                        onTurnstileCancel: {
                            model.cancelTurnstile()
                        }
                    )
                }
            }
            .chogumiCanvasBackground()
            .refreshable {
                if model.isCommunityEnabled {
                    await model.refreshCommentsOnly()
                } else {
                    await model.reloadAll()
                }
            }
            .onChange(of: reading.floors.count) { _, _ in
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .onChange(of: focusPostId) { _, _ in
                didScrollToFocusPost = false
                model.quoteJumpState.clear()
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .onAppear {
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .commentModerationHost(controller: moderationController, container: container)
            .commentReactionUsersHost(
                state: reactionUsersState,
                threads: model.threadsLoad.valueOrNil ?? [],
                container: container,
                onOpenUser: navigation.onOpenUser
            )
        }
    }

    private func jumpToPost(_ targetPostId: Int, proxy: ScrollViewProxy, reading: FloorReading) {
        guard let floorIndex = reading.floorIndexByPostMap[targetPostId],
              reading.floors.indices.contains(floorIndex) else {
            return
        }
        let thread = reading.floors[floorIndex].thread
        let anchorId = thread.anchor.id
        floorExpansionStore.expandRepliesIfNeededForTarget(
            postId: targetPostId,
            anchorId: anchorId,
            replies: thread.replies
        )
        proxy.scrollTo(anchorId, anchor: .top)
        if targetPostId != anchorId {
            Task { @MainActor in
                proxy.scrollTo(targetPostId, anchor: .center)
            }
        }
    }

    private func scrollToFocusedFloorIfNeeded(proxy: ScrollViewProxy, reading: FloorReading) {
        guard !didScrollToFocusPost,
              let focusPostId,
              let floorIndex = reading.floorIndexByPostMap[focusPostId],
              reading.floors.indices.contains(floorIndex) else {
            return
        }
        didScrollToFocusPost = true
        let thread = reading.floors[floorIndex].thread
        let anchorId = thread.anchor.id
        floorExpansionStore.expandRepliesIfNeededForTarget(
            postId: focusPostId,
            anchorId: anchorId,
            replies: thread.replies
        )
        proxy.scrollTo(anchorId, anchor: .top)
        if focusPostId != anchorId {
            Task { @MainActor in
                proxy.scrollTo(focusPostId, anchor: .center)
            }
        }
    }

    private func episodeSummaryCard(_ episode: EpisodeBo) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let epNumber = ChogumiTextFormatting.episodeBadgeText(episode.sort)
        var metaParts: [String] = []
        if let typeLabel = EpisodeDisplayText.typeLabel(episode.type) {
            metaParts.append(typeLabel)
        }
        if !episode.airdate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            metaParts.append("首播 \(episode.airdate)")
        }
        if !episode.duration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            metaParts.append("时长 \(episode.duration)")
        }

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            if let parent = model.parentSubject, let onOpenParentSubject {
                Button {
                    onOpenParentSubject(parent.id)
                } label: {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: parent.displayName)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.accent)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(.caption2, design: .default, weight: .semibold))
                            .foregroundStyle(ChogumiColors.accent)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(
                        verbatim: episode.displayName.isEmpty
                            ? "第 \(epNumber) 话"
                            : "EP \(epNumber)  \(episode.displayName)"
                    )
                    .font(ChogumiTypography.cardTitle.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.frame(in: .named("episode-scroll-content")).maxY
                    } action: { _, titleBottomY in
                        if titleBottomY > ChogumiScrollTuckTitleMetrics.bandHeight {
                            summaryCardCollapseThreshold = titleBottomY
                            titleTuck?.update(
                                progress: ChogumiScrollTuckTitleMetrics.progress(
                                    scrollOffsetY: lastScrollOffsetY,
                                    threshold: titleBottomY
                                )
                            )
                        }
                    }

                    if !episode.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       episode.name != episode.displayName {
                        Text(verbatim: episode.name)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }

                    if !metaParts.isEmpty {
                        MetaText(
                            metaParts,
                            font: ChogumiTypography.meta.monospacedDigit(),
                            color: ChogumiColors.inkSecondary,
                            lineLimit: 1
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            let trimmedDesc = episode.desc.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedDesc.isEmpty {
                Divider()
                    .overlay(ChogumiColors.strokeSubtle)

                CollapsibleTextBlock(
                    text: trimmedDesc,
                    collapsedLineLimit: 3
                )
            }
        }
        .padding(ChogumiSpacing.md)
        .background(shape.fill(ChogumiColors.elevated))
        .overlay {
            shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
    }
}

// MARK: - 排序菜单

struct EpisodeSortMenuButton: View {
    @Binding var sort: TopicSort
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            ForEach(TopicSort.allCases, id: \.self) { option in
                Button {
                    withAnimation(
                        ChogumiMotion.resolved(
                            ChogumiMotion.tapPlace,
                            reducedMotion: reduceMotion,
                            allowCrossFade: false
                        )
                    ) {
                        sort = option
                    }
                } label: {
                    if sort == option {
                        SwiftUI.Label {
                            Text(verbatim: CommunityDisplayText.label(for: option))
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text(verbatim: CommunityDisplayText.label(for: option))
                    }
                }
            }
        } label: {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: CommunityDisplayText.label(for: sort))
                    .font(ChogumiTypography.badge)
                Image(systemName: "arrow.up.arrow.down")
                    .font(ChogumiTypography.badge)
                    .accessibilityHidden(true)
            }
        }
    }
}
