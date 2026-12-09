import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

/// 私信对话页入口目标：已知会话 ID，或指定对方用户名（首封新建 / 自动查找已有会话）。
enum PmChatTarget: Hashable, Sendable {
    case conversation(id: Int)
    case peer(username: String, displayName: String)
}

/// 私信对话页就绪载体：对方资料与已有会话（`conversation == nil` 表示尚未有过往来，将发送第一封）。
struct PmChatState: Sendable, Equatable {
    let peer: UserBo
    let conversation: PmConversation?
}

/// 站内短信会话状态机（对齐安卓 `PmConversationViewModel` 已验证边界）：
/// - `AsyncSerialLock` 串行队列隔离会话刷新与单封删除，防止删信与确认重读交错；
/// - 发送失败落入 `.timeout` / `.interrupted` 时自动重读会话确认是否已在服务端落地；
/// - 删光最后一封导致会话消失时只触发一次 `onGone` 返回收件箱；
/// - 接入 `DraftRepository`（`PostDraftKind.pm`，已知正数 UID 按 UID 分桶、未知 UID 按收件人用户名分桶）防切换主题或退出丢字。
@Observable
@MainActor
final class PmConversationViewModel {
    let target: PmChatTarget
    let container: AppContainer

    private(set) var chatLoad: Load<PmChatState?> = .pending
    private(set) var selectedThreadId: Int?
    var isNewTopicMode = false
    var draftTitle = "" {
        didSet {
            guard !isHydratingDraft, draftTitle != oldValue else { return }
            composerEditGeneration &+= 1
            hasUserEditedCurrentTarget = true
            scheduleDraftPersistence()
        }
    }
    var draftBody = "" {
        didSet {
            guard !isHydratingDraft, draftBody != oldValue else { return }
            composerEditGeneration &+= 1
            hasUserEditedCurrentTarget = true
            scheduleDraftPersistence()
        }
    }
    private(set) var isSending = false
    private(set) var isErasing = false
    var pendingEraseMessage: PmMessage?
    private(set) var scrollToBottomToken = 0

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private var composerEditGeneration: UInt64 = 0
    @ObservationIgnored private var hasUserEditedCurrentTarget = false
    @ObservationIgnored private var conversationId: Int?
    @ObservationIgnored private var goneNotified = false
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var sendTask: Task<Void, Never>?
    @ObservationIgnored private var eraseTask: Task<Void, Never>?
    @ObservationIgnored private var draftBindTask: Task<Void, Never>?
    @ObservationIgnored private var draftSaveTask: Task<Void, Never>?
    @ObservationIgnored private var draftLoadTask: Task<Void, Never>?
    @ObservationIgnored private var draftOwner: DraftOwner?
    @ObservationIgnored private var activeDraftKey: String?
    @ObservationIgnored private var isHydratingDraft = false
    @ObservationIgnored private var conversationQueueTail: Task<Void, Never>?
    #if DEBUG
    @ObservationIgnored private(set) var isPreviewFixture = false
    #endif

    init(target: PmChatTarget, container: AppContainer) {
        self.target = target
        self.container = container
        if case .conversation(let id) = target {
            self.conversationId = id
        }
    }

    #if DEBUG
    static func makePreview(
        peer: UserBo,
        conversation: PmConversation,
        container: AppContainer
    ) -> PmConversationViewModel {
        let model = PmConversationViewModel(target: .conversation(id: conversation.id), container: container)
        model.isPreviewFixture = true
        model.hasStarted = true
        model.chatLoad = .ready(PmChatState(peer: peer, conversation: conversation), fromCache: false)
        model.selectedThreadId = conversation.canReply ? (conversation.replyThreadId ?? conversation.threads.last?.id) : nil
        return model
    }
    #endif

    isolated deinit {
        cancelAllTasks()
    }

    var currentChat: PmChatState? {
        chatLoad.valueOrNil ?? nil
    }

    var currentConversation: PmConversation? {
        currentChat?.conversation
    }

    var resolvedPeer: UserBo? {
        currentChat?.peer
    }

    var fallbackPeerTitle: String {
        if let peer = resolvedPeer {
            return peer.displayName
        }
        switch target {
        case .conversation:
            return "私信对话"
        case .peer(let username, let displayName):
            let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedName.isEmpty {
                return trimmedName
            }
            return username.isEmpty ? "私信对话" : "@\(username)"
        }
    }

    var peerUserKey: String? {
        if let peer = resolvedPeer {
            return userKeyOrNull(username: peer.username, uid: peer.id)
        }
        if case .peer(let username, _) = target {
            return userKeyOrNull(username: username, uid: 0)
        }
        return nil
    }

    var webURL: URL {
        if let cid = conversationId {
            return BgmWeb.pmConversationURL(id: cid)
        }
        if let peerId = resolvedPeer?.id, peerId > 0 {
            return BgmWeb.pmComposeURL(userId: peerId)
        }
        if case .peer = target {
            return BgmWeb.pmComposeURL
        }
        return BgmWeb.pmInboxURL(page: 1)
    }

    var timelineRows: [PmTimelineRow] {
        guard let conversation = currentConversation else { return [] }
        return PmConversationTimeline.buildRows(from: conversation)
    }

    var activeReplyTarget: PmReplyTarget? {
        guard let chat = currentChat else { return nil }
        return PmReplyTarget.resolveForChat(
            peer: chat.peer,
            conversation: chat.conversation,
            selectedThreadId: selectedThreadId
        )
    }

    var showsTitleField: Bool {
        guard let chat = currentChat, activeReplyTarget != nil else { return false }
        return chat.conversation == nil || isNewTopicMode
    }

    private var isSessionAuthenticated: Bool {
        #if DEBUG
        if isPreviewFixture { return true }
        #endif
        return container.isAuthenticated
    }

    var canCompose: Bool {
        isSessionAuthenticated && activeReplyTarget != nil
    }

    var isReadOnlyConversation: Bool {
        guard isSessionAuthenticated, let conversation = currentConversation else { return false }
        return conversation.isReadOnly
    }

    var trimmedBodyLength: Int {
        draftBody.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    var isOverBodyLimit: Bool {
        trimmedBodyLength > PmComposeConstraints.maxBodyLength
    }

    var canSend: Bool {
        canCompose
            && !isSending
            && !isErasing
            && trimmedBodyLength > 0
            && !isOverBodyLimit
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        guard container.isAuthenticated else { return }
        startDraftOwnerBind()
        loadInitial(surfaceFailure: false)
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        flushDraftBeforeLeaving()
        sessionGeneration &+= 1
        cancelAllTasks()
        draftOwner = nil
        activeDraftKey = nil
        goneNotified = false
        selectedThreadId = nil
        isNewTopicMode = false
        pendingEraseMessage = nil
        isSending = false
        isErasing = false
        composerEditGeneration &+= 1
        hasUserEditedCurrentTarget = false
        isHydratingDraft = true
        draftTitle = ""
        draftBody = ""
        isHydratingDraft = false
        chatLoad = .pending
        if case .conversation(let id) = target {
            conversationId = id
        } else {
            conversationId = nil
        }

        guard hasStarted, container.isAuthenticated else { return }
        startDraftOwnerBind()
        loadInitial(surfaceFailure: false)
    }

    func renewSession() {
        guard hasStarted, container.isAuthenticated else { return }
        flushDraftBeforeLeaving()
        sessionGeneration &+= 1
        cancelAllTasks()
        isSending = false
        isErasing = false
        pendingEraseMessage = nil
        draftOwner = nil
        activeDraftKey = nil
        chatLoad = .pending
        startDraftOwnerBind()
        loadInitial(surfaceFailure: false)
    }

    func retry() {
        guard container.isAuthenticated else { return }
        loadInitial(surfaceFailure: false)
    }

    func refresh() async {
        guard container.isAuthenticated else { return }
        if currentChat != nil {
            await reloadQueuedAndWait(surfaceFailure: true)
        } else {
            loadInitial(surfaceFailure: false)
            if let task = loadTask {
                await task.value
            }
        }
    }

    func selectReplyThread(_ threadId: Int?) {
        guard !isSending, canCompose, currentConversation != nil else { return }
        if selectedThreadId == threadId {
            if isNewTopicMode {
                isNewTopicMode = false
                if !draftTitle.isEmpty {
                    draftTitle = ""
                }
            }
            return
        }
        transitionToSelectedThread(threadId, includeTitle: showsTitleField)
    }

    func toggleNewTopicMode() {
        guard !isSending, canCompose, currentConversation != nil else { return }
        isNewTopicMode.toggle()
        if !isNewTopicMode {
            draftTitle = ""
        }
    }

    func send(onSuccess: (@MainActor () -> Void)? = nil) {
        guard canSend, let replyTarget = activeReplyTarget, let expectedSession = container.accountSession else { return }
        let rawTitleSnapshot = draftTitle
        let rawBodySnapshot = draftBody
        let body = rawBodySnapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = showsTitleField ? rawTitleSnapshot.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let outgoing = replyTarget.makeDraft(title: title, body: body)
        let sentDraftKey = replyTarget.draftKey
        let sentEditGeneration = composerEditGeneration
        let currentConversationId = conversationId
        let generation = sessionGeneration
        let pmRepo = container.pmRepository

        isSending = true
        sendTask?.cancel()
        sendTask = Task { [weak self] in
            defer {
                if let self, self.sessionGeneration == generation {
                    self.isSending = false
                }
            }
            do {
                let outcome = try await pmRepo.send(
                    draft: outgoing,
                    conversationId: currentConversationId,
                    expectedSession: expectedSession
                )
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == generation,
                      self.container.accountSession == expectedSession else { return }
                switch outcome {
                case .success(let resolvedId):
                    self.conversationId = resolvedId
                    let draftUnchanged = self.activeReplyTarget?.draftKey == sentDraftKey
                        && self.composerEditGeneration == sentEditGeneration
                        && self.draftTitle == rawTitleSnapshot
                        && self.draftBody == rawBodySnapshot
                    if draftUnchanged {
                        self.draftSaveTask?.cancel()
                        self.draftSaveTask = nil
                        self.composerEditGeneration &+= 1
                        self.hasUserEditedCurrentTarget = false
                        self.isHydratingDraft = true
                        self.draftTitle = ""
                        self.draftBody = ""
                        self.isNewTopicMode = false
                        self.isHydratingDraft = false
                        if let owner = self.draftOwner {
                            _ = try? await self.container.draftRepository.discardPostDraft(
                                owner: owner,
                                kind: .pm,
                                key: sentDraftKey
                            )
                        }
                    }
                    await self.reloadQueuedAndWait(surfaceFailure: true)
                    guard !Task.isCancelled,
                          self.sessionGeneration == generation,
                          self.container.accountSession == expectedSession else { return }
                    self.scrollToBottomToken &+= 1
                    onSuccess?()

                case .failed(let failure):
                    if failure == .timeout || failure == .interrupted {
                        await self.reloadQueuedAndWait(surfaceFailure: false)
                    }
                    self.reportFailure(failure)
                }
            } catch {
                // 任务取消静默结束。
            }
        }
    }

    func confirmErase(onGone: @escaping @MainActor () -> Void) {
        guard let message = pendingEraseMessage,
              let cid = conversationId,
              !isErasing, let expectedSession = container.accountSession else { return }
        pendingEraseMessage = nil
        isErasing = true

        let generation = sessionGeneration
        let pmRepo = container.pmRepository

        eraseTask?.cancel()
        eraseTask = Task { [weak self] in
            defer {
                if let self, self.sessionGeneration == generation {
                    self.isErasing = false
                }
            }
            guard let self,
                  !Task.isCancelled,
                  self.sessionGeneration == generation else { return }
            await self.enqueueConversationOp { [weak self] in
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == generation else { return }
                do {
                    let outcome = try await pmRepo.erase(conversationId: cid, messageId: message.id, expectedSession: expectedSession)
                    guard !Task.isCancelled,
                          self.sessionGeneration == generation,
                          self.container.accountSession == expectedSession else { return }
                    switch outcome {
                    case .success(let updated):
                        self.loadGeneration &+= 1
                        self.loadTask?.cancel()
                        self.loadTask = nil
                        if let updated {
                            let previousShowsTitleField = self.showsTitleField
                            let peer: UserBo = if let existing = self.resolvedPeer, existing.id > 0 {
                                existing
                            } else {
                                updated.peer
                            }
                            self.chatLoad = .ready(PmChatState(peer: peer, conversation: updated), fromCache: false)
                            self.reconcileSelectedThread(
                                with: updated,
                                peer: peer,
                                previousShowsTitleField: previousShowsTitleField
                            )
                        } else {
                            self.chatLoad = .ready(nil, fromCache: false)
                            if !self.goneNotified {
                                self.goneNotified = true
                                onGone()
                            }
                        }
                    case .failed(let failure):
                        self.reportFailure(failure)
                    }
                } catch {
                    // 取消静默退出。
                }
            }
        }
    }

    func flushDraftBeforeLeaving() {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        stageCurrentDraftIfPossible()
        let draftRepo = container.draftRepository
        Task {
            _ = try? await draftRepo.flushPending()
        }
    }

    // MARK: - Private

    private func cancelAllTasks() {
        loadGeneration &+= 1
        loadTask?.cancel()
        loadTask = nil
        sendTask?.cancel()
        sendTask = nil
        eraseTask?.cancel()
        eraseTask = nil
        conversationQueueTail?.cancel()
        conversationQueueTail = nil
        draftBindTask?.cancel()
        draftBindTask = nil
        draftSaveTask?.cancel()
        draftSaveTask = nil
        draftLoadTask?.cancel()
        draftLoadTask = nil
    }

    private func startDraftOwnerBind() {
        draftBindTask?.cancel()
        let generation = sessionGeneration
        draftBindTask = Task { [weak self] in
            await self?.bindDraftOwner(expectedGeneration: generation)
        }
    }

    private func enqueueConversationOp(_ op: @escaping @MainActor () async -> Void) async {
        let previous = conversationQueueTail
        let current = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled else { return }
            await op()
        }
        conversationQueueTail = current
        await withTaskCancellationHandler {
            await current.value
        } onCancel: {
            current.cancel()
        }
    }

    private func loadInitial(surfaceFailure: Bool) {
        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        guard let expectedSession = container.accountSession else { return }
        if currentChat == nil {
            chatLoad = .pending
        }

        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.performRead(generation: generation, expectedSession: expectedSession, surfaceFailure: surfaceFailure)
        }
    }

    private func reloadQueuedAndWait(surfaceFailure: Bool) async {
        guard let expectedSession = container.accountSession else { return }
        await enqueueConversationOp { [weak self] in
            guard let self, !Task.isCancelled else { return }
            self.loadGeneration &+= 1
            let generation = self.loadGeneration
            await self.performRead(
                generation: generation,
                expectedSession: expectedSession,
                surfaceFailure: surfaceFailure
            )
        }
    }

    private func performRead(
        generation: UInt64,
        expectedSession: AccountSession,
        surfaceFailure: Bool
    ) async {
        let knownPeer = currentChat?.peer
        let knownConversationId = conversationId
        let target = self.target
        let userRepo = container.userRepository
        let pmRepo = container.pmRepository

        do {
            let resolvedPeer: UserBo?
            if let knownPeer, knownPeer.id > 0 {
                resolvedPeer = knownPeer
            } else if case .peer(let username, _) = target {
                switch try await fetchSettledUser(username: username, userRepository: userRepo) {
                case .success(let user):
                    resolvedPeer = user
                case .failed(let failure):
                    applyReadFailure(
                        failure,
                        generation: generation,
                        expectedSession: expectedSession,
                        surfaceFailure: surfaceFailure
                    )
                    return
                }
            } else {
                resolvedPeer = nil
            }

            let conversationOutcome: Outcome<PmConversation?>
            if let cid = knownConversationId {
                conversationOutcome = try await pmRepo.conversation(id: cid, expectedSession: expectedSession)
            } else if let peer = resolvedPeer {
                conversationOutcome = try await pmRepo.findConversation(peer: peer, expectedSession: expectedSession)
            } else {
                conversationOutcome = .success(nil)
            }

            guard !Task.isCancelled,
                  loadGeneration == generation,
                  container.accountSession == expectedSession else { return }

            switch conversationOutcome {
            case .success(let conversation):
                if let conversation {
                    conversationId = conversation.id
                }
                if let peer = resolvedPeer ?? conversation?.peer {
                    let previousShowsTitleField = showsTitleField
                    chatLoad = .ready(PmChatState(peer: peer, conversation: conversation), fromCache: false)
                    reconcileSelectedThread(
                        with: conversation,
                        peer: peer,
                        previousShowsTitleField: previousShowsTitleField
                    )
                } else {
                    chatLoad = .ready(nil, fromCache: false)
                }

            case .failed(let failure):
                applyReadFailure(
                    failure,
                    generation: generation,
                    expectedSession: expectedSession,
                    surfaceFailure: surfaceFailure
                )
            }
        } catch {
            // 取消静默退出。
        }
    }

    private func applyReadFailure(
        _ failure: Failure,
        generation: UInt64,
        expectedSession: AccountSession,
        surfaceFailure: Bool
    ) {
        guard !Task.isCancelled,
              loadGeneration == generation,
              container.accountSession == expectedSession else { return }
        let failed: Load<PmChatState?> = .failed(failure)
        if surfaceFailure, let hidden = chatLoad.hiddenFailure(of: failed) {
            reportFailure(hidden)
        }
        chatLoad = chatLoad.advance(to: failed)
    }

    private func reconcileSelectedThread(
        with conversation: PmConversation?,
        peer: UserBo,
        previousShowsTitleField: Bool
    ) {
        let nextThreadId: Int?
        if let conversation, conversation.canReply {
            if let existing = selectedThreadId,
               conversation.threads.contains(where: { $0.id == existing }) {
                nextThreadId = existing
            } else {
                nextThreadId = conversation.replyThreadId ?? conversation.threads.last?.id
            }
        } else {
            nextThreadId = nil
        }
        let nextDraftKey = PmReplyTarget.resolveForChat(
            peer: peer,
            conversation: conversation,
            selectedThreadId: nextThreadId
        )?.draftKey
        if nextDraftKey == nil {
            isNewTopicMode = false
        }
        let threadChanged = selectedThreadId != nil && nextThreadId != selectedThreadId
        let draftKeyChanged = activeDraftKey != nil && nextDraftKey != nil && activeDraftKey != nextDraftKey
        if threadChanged || draftKeyChanged {
            transitionToSelectedThread(nextThreadId, includeTitle: previousShowsTitleField)
        } else {
            selectedThreadId = nextThreadId
            hydrateDraftForActiveTarget()
        }
    }

    private func transitionToSelectedThread(_ nextThreadId: Int?, includeTitle: Bool) {
        let hadEditedDraft = hasUserEditedCurrentTarget
        stageCurrentDraftIfPossible(includeTitle: includeTitle)
        draftSaveTask?.cancel()
        draftSaveTask = nil
        if hadEditedDraft {
            let draftRepo = container.draftRepository
            Task {
                _ = try? await draftRepo.flushPending()
            }
        }
        draftLoadTask?.cancel()
        draftLoadTask = nil
        isNewTopicMode = false
        selectedThreadId = nextThreadId
        activeDraftKey = nil
        composerEditGeneration &+= 1
        hasUserEditedCurrentTarget = false
        isHydratingDraft = true
        draftTitle = ""
        draftBody = ""
        isHydratingDraft = false
        hydrateDraftForActiveTarget()
    }

    private func bindDraftOwner(expectedGeneration: UInt64) async {
        guard let expectedSession = container.accountSession else { return }
        let owner = try? await container.draftRepository.bind().valueOrNil
        guard !Task.isCancelled,
              sessionGeneration == expectedGeneration,
              container.accountSession == expectedSession, owner?.session == expectedSession else { return }
        draftOwner = owner
        hydrateDraftForActiveTarget()
    }

    private func hydrateDraftForActiveTarget() {
        guard let target = activeReplyTarget, let owner = draftOwner else { return }
        let nextKey = target.draftKey
        guard activeDraftKey != nextKey else { return }
        activeDraftKey = nextKey
        if hasUserEditedCurrentTarget {
            scheduleDraftPersistence()
            return
        }
        let expectedState = container.sessionState
        let expectedSessionGen = sessionGeneration
        let expectedEditGen = composerEditGeneration
        let draftRepo = container.draftRepository

        draftLoadTask?.cancel()
        draftLoadTask = Task { [weak self] in
            let loaded = try? await draftRepo.loadPostDraft(owner: owner, kind: .pm, key: nextKey).valueOrNil ?? nil
            guard let self,
                  !Task.isCancelled,
                  self.sessionGeneration == expectedSessionGen,
                  self.container.sessionState == expectedState,
                  self.activeDraftKey == nextKey,
                  !self.hasUserEditedCurrentTarget,
                  self.composerEditGeneration == expectedEditGen else { return }
            self.isHydratingDraft = true
            self.draftTitle = loaded?.title ?? ""
            self.draftBody = loaded?.text ?? ""
            if self.currentConversation != nil && !(loaded?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                self.isNewTopicMode = true
            }
            self.isHydratingDraft = false
        }
    }

    private func stageCurrentDraftIfPossible(includeTitle: Bool? = nil) {
        guard let owner = draftOwner,
              let key = activeDraftKey,
              hasUserEditedCurrentTarget else { return }
        let titleToSave = (includeTitle ?? showsTitleField) ? draftTitle : ""
        try? container.draftRepository.stagePostDraft(
            owner: owner,
            kind: .pm,
            key: key,
            draft: ComposerDraft(title: titleToSave, text: draftBody)
        )
    }

    private func scheduleDraftPersistence() {
        stageCurrentDraftIfPossible()
        draftSaveTask?.cancel()
        let draftRepo = container.draftRepository
        draftSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            _ = try? await draftRepo.flushPending()
        }
    }

    private func reportFailure(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }

    private func fetchSettledUser(
        username: String,
        userRepository: UserRepository
    ) async throws(CancellationError) -> Outcome<UserBo> {
        let stream = await userRepository.getUser(username: username, refresh: false)
        var lastReady: UserBo?
        var lastFailure: Failure?
        for await load in stream {
            if Task.isCancelled { throw CancellationError() }
            switch load {
            case .pending:
                continue
            case .ready(let user, let fromCache):
                lastReady = user
                if !fromCache {
                    return .success(user)
                }
            case .failed(let failure):
                lastFailure = failure
            }
        }
        if let lastReady {
            return .success(lastReady)
        }
        return .failed(lastFailure ?? .unknown)
    }
}
