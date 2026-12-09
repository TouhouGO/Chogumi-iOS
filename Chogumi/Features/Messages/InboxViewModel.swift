import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 统一消息中心状态机（同时承接社区通知 `.notices` 与站内短信 `.messages`）：
/// - 点开通知立即乐观置灰并去红点，写入失败原位回滚并提示，成功后重读列表使在途旧读作废；
/// - 短信收件箱复用共享 `Pager`，仅在 `pmRepository.conversationsRead()` 确认读成功后消除对应行未读数；
/// - 账号切换或退出登录时立刻清空本地状态并取消在途任务，所有写操作均带会话校验防止跨号串写。
@Observable
@MainActor
final class InboxViewModel {
    let container: AppContainer

    var activeTab: InboxTab
    private(set) var noticesLoad: Load<[NoticeBo]> = .pending
    private(set) var conversationsList: PagedList<PmConversationSummary> = PagedList()
    var isRecipientPickerPresented = false
    private(set) var isMarkingAllNotices = false
    private(set) var isMarkingAllMessages = false

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private var noticesGeneration: UInt64 = 0
    @ObservationIgnored private var noticesTask: Task<Void, Never>?
    @ObservationIgnored private var conversationsReadTask: Task<Void, Never>?
    @ObservationIgnored private var markAllNoticesTask: Task<Void, Never>?
    @ObservationIgnored private var markAllMessagesTask: Task<Void, Never>?
    @ObservationIgnored private var markSingleNoticeTasks: [Int: (token: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var conversationsPager: Pager<PmConversationSummary, PmConversationSummary>?

    init(initialTab: InboxTab, container: AppContainer) {
        self.activeTab = initialTab
        self.container = container
    }

    isolated deinit {
        cancelAllTasks()
    }

    var unreadNoticeCount: Int {
        container.unreadNoticeCount
    }

    var unreadMessageCount: Int {
        container.unreadMessageCount
    }

    var canMarkAllNoticesRead: Bool {
        container.isAuthenticated
            && unreadNoticeCount > 0
            && !isMarkingAllNotices
    }

    var canMarkAllMessagesRead: Bool {
        container.isAuthenticated
            && unreadMessageCount > 0
            && !isMarkingAllMessages
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        guard container.isAuthenticated else { return }
        observeConversationsRead()
        loadNotices(showSpinnerIfEmpty: true, surfaceFailure: false)
        startConversationsPagerIfNeeded()
    }

    /// 从通知目标或私信会话返回时静默对账，保留当前列表避免闪烁。
    func handleReappear() {
        guard hasStarted, container.isAuthenticated else { return }
        if noticesLoad.valueOrNil != nil {
            loadNotices(showSpinnerIfEmpty: false, surfaceFailure: true)
        }
        if let pager = conversationsPager, !pager.isActive {
            if !conversationsList.items.isEmpty {
                pager.reload(showIndicator: false) { [weak self] failure in
                    if failure != .sessionChanged && failure != .notLoggedIn {
                        self?.container.failureNotices.post(failure: failure)
                    }
                }
            } else if conversationsList.error == nil && !conversationsList.isLoading {
                pager.reload(showIndicator: false)
            }
        }
    }

    func handleSessionChange() {
        sessionGeneration &+= 1
        cancelAllTasks()
        conversationsPager?.clear()
        conversationsPager = nil
        noticesLoad = .pending
        conversationsList = PagedList()
        isRecipientPickerPresented = false
        isMarkingAllNotices = false
        isMarkingAllMessages = false

        guard hasStarted, container.isAuthenticated else { return }
        observeConversationsRead()
        loadNotices(showSpinnerIfEmpty: true, surfaceFailure: false)
        startConversationsPagerIfNeeded()
    }

    func renewSession() {
        guard hasStarted, container.isAuthenticated else { return }
        sessionGeneration &+= 1
        cancelAllTasks()
        isMarkingAllNotices = false
        isMarkingAllMessages = false
        observeConversationsRead()
        loadNotices(showSpinnerIfEmpty: true, surfaceFailure: false)
        // 网页 Cookie 可能已经变更，从首页重新核验短信访问权，保留用户选中的分段。
        ensureConversationsPager().refresh()
    }

    func refreshActiveTab() async {
        guard container.isAuthenticated else { return }
        switch activeTab {
        case .notices:
            await refreshNotices()
        case .messages:
            let pager = ensureConversationsPager()
            if conversationsList.items.isEmpty {
                pager.refresh()
            } else {
                pager.reload { [weak self] failure in
                    if failure != .sessionChanged && failure != .notLoggedIn {
                        self?.container.failureNotices.post(failure: failure)
                    }
                }
            }
            await pager.waitForIdle()
            await container.refreshUnreadCount()
        }
    }

    func retryNotices() {
        guard container.isAuthenticated else { return }
        loadNotices(showSpinnerIfEmpty: true, surfaceFailure: false)
    }

    func retryConversations() {
        guard container.isAuthenticated else { return }
        ensureConversationsPager().refresh()
    }

    func loadMoreConversations() {
        guard container.isAuthenticated else { return }
        ensureConversationsPager().loadMore()
    }

    /// 点击单条通知时乐观置为已读，失败回滚并提示，成功后重读通知列表作废在途旧读。
    func markRead(_ notice: NoticeBo) {
        guard let expectedSession = container.accountSession, expectedSession.isAuthenticated, notice.unread else { return }
        setNoticeUnread(id: notice.id, unread: false)

        let generation = sessionGeneration
        let token = UUID()
        let repo = container.notificationRepository

        markSingleNoticeTasks[notice.id]?.task.cancel()
        let task = Task { [weak self] in
            defer {
                if let self,
                   self.sessionGeneration == generation,
                   self.markSingleNoticeTasks[notice.id]?.token == token {
                    self.markSingleNoticeTasks[notice.id] = nil
                }
            }
            do {
                let outcome = try await repo.markRead(id: notice.id, expectedSession: expectedSession)
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == generation,
                      self.container.accountSession == expectedSession else { return }
                switch outcome {
                case .success:
                    self.loadNotices(showSpinnerIfEmpty: false, surfaceFailure: false)
                case .failed(let failure):
                    self.setNoticeUnread(id: notice.id, unread: true)
                    self.reportWriteFailure(failure)
                }
            } catch {
                // 任务被取消时静默收尾。
            }
        }
        markSingleNoticeTasks[notice.id] = (token: token, task: task)
    }

    func markAllNoticesAsRead() {
        guard canMarkAllNoticesRead, let expectedSession = container.accountSession else { return }
        isMarkingAllNotices = true
        let generation = sessionGeneration
        let repo = container.notificationRepository

        markAllNoticesTask?.cancel()
        markAllNoticesTask = Task { [weak self] in
            defer {
                if let self, self.sessionGeneration == generation {
                    self.isMarkingAllNotices = false
                }
            }
            do {
                let outcome = try await repo.markAllAsRead(expectedSession: expectedSession)
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == generation,
                      self.container.accountSession == expectedSession else { return }
                switch outcome {
                case .success:
                    if case .ready(let notices, let fromCache) = self.noticesLoad {
                        self.noticesLoad = .ready(notices.map { $0.withUnread(false) }, fromCache: fromCache)
                    }
                    self.loadNotices(showSpinnerIfEmpty: false, surfaceFailure: false)
                case .failed(let failure):
                    self.reportWriteFailure(failure)
                }
            } catch {
                // 取消静默退出。
            }
        }
    }

    func markAllMessagesRead() {
        guard canMarkAllMessagesRead, let expectedSession = container.accountSession else { return }
        isMarkingAllMessages = true
        let generation = sessionGeneration
        let repo = container.notificationRepository

        markAllMessagesTask?.cancel()
        markAllMessagesTask = Task { [weak self] in
            defer {
                if let self, self.sessionGeneration == generation {
                    self.isMarkingAllMessages = false
                }
            }
            do {
                let outcome = try await repo.markAllMessagesRead(expectedSession: expectedSession)
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == generation,
                      self.container.accountSession == expectedSession else { return }
                switch outcome {
                case .success:
                    self.conversationsPager?.edit { rows in
                        rows.map { row in
                            PmConversationSummary(
                                id: row.id,
                                peer: row.peer,
                                date: row.date,
                                preview: row.preview,
                                unread: 0
                            )
                        }
                    }
                case .failed(let failure):
                    self.reportWriteFailure(failure)
                }
            } catch {
                // 取消静默退出。
            }
        }
    }

    // MARK: - Private

    private func cancelAllTasks() {
        noticesGeneration &+= 1
        noticesTask?.cancel()
        noticesTask = nil
        conversationsReadTask?.cancel()
        conversationsReadTask = nil
        markAllNoticesTask?.cancel()
        markAllNoticesTask = nil
        markAllMessagesTask?.cancel()
        markAllMessagesTask = nil
        for entry in markSingleNoticeTasks.values {
            entry.task.cancel()
        }
        markSingleNoticeTasks.removeAll()
    }

    private func observeConversationsRead() {
        conversationsReadTask?.cancel()
        let pmRepo = container.pmRepository
        let expectedState = container.sessionState
        conversationsReadTask = Task { [weak self] in
            let stream = await pmRepo.conversationsRead()
            for await readId in stream {
                guard !Task.isCancelled, let self else { break }
                guard self.container.sessionState == expectedState else { break }
                if self.conversationsList.items.contains(where: { $0.id == readId && $0.unread > 0 }) {
                    self.conversationsPager?.edit { rows in
                        rows.map { row in
                            guard row.id == readId else { return row }
                            return PmConversationSummary(
                                id: row.id,
                                peer: row.peer,
                                date: row.date,
                                preview: row.preview,
                                unread: 0
                            )
                        }
                    }
                }
            }
        }
    }

    private func startConversationsPagerIfNeeded() {
        let pager = ensureConversationsPager()
        if conversationsList.items.isEmpty && !pager.isActive {
            pager.refresh()
        }
    }

    private func ensureConversationsPager() -> Pager<PmConversationSummary, PmConversationSummary> {
        if let existing = conversationsPager {
            return existing
        }
        let pmRepo = container.pmRepository
        let pager = Pager<PmConversationSummary, PmConversationSummary>(
            read: { [weak self] in
                self?.conversationsList ?? PagedList()
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var next = self.conversationsList
                mutate(&next)
                self.conversationsList = next
            },
            idOf: { $0.id },
            fetchPage: { [weak self] position in
                guard let session = await self?.container.accountSession else { return .failed(.notLoggedIn) }
                return try await pmRepo.conversations(position: position, expectedSession: session)
            }
        )
        conversationsPager = pager
        return pager
    }

    private func refreshNotices() async {
        loadNotices(showSpinnerIfEmpty: false, surfaceFailure: true)
        if let task = noticesTask {
            await task.value
        }
    }

    private func loadNotices(showSpinnerIfEmpty: Bool, surfaceFailure: Bool) {
        noticesTask?.cancel()
        noticesGeneration &+= 1
        let generation = noticesGeneration
        let expectedState = container.sessionState
        let repo = container.notificationRepository

        if showSpinnerIfEmpty && noticesLoad.valueOrNil == nil {
            noticesLoad = .pending
        }

        noticesTask = Task { [weak self] in
            do {
                let outcome = try await repo.getNotifications()
                guard let self,
                      !Task.isCancelled,
                      self.noticesGeneration == generation,
                      self.container.sessionState == expectedState else { return }
                switch outcome {
                case .success(let notices):
                    self.noticesLoad = .ready(notices, fromCache: false)
                case .failed(let failure):
                    let failedLoad: Load<[NoticeBo]> = .failed(failure)
                    if surfaceFailure, let hidden = self.noticesLoad.hiddenFailure(of: failedLoad) {
                        self.reportWriteFailure(hidden)
                    }
                    self.noticesLoad = self.noticesLoad.advance(to: failedLoad)
                }
            } catch {
                // 取消静默退出。
            }
        }
    }

    private func setNoticeUnread(id: Int, unread: Bool) {
        guard case .ready(let notices, let fromCache) = noticesLoad else { return }
        noticesLoad = .ready(
            notices.map { $0.id == id ? $0.withUnread(unread) : $0 },
            fromCache: fromCache
        )
    }

    private func reportWriteFailure(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }
}
