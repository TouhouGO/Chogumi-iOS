import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 小组详情状态模型（头部 + 帖子分页 + 成员写防竞态 + 置顶/屏蔽）

struct GroupWebFallbackPrompt: Identifiable, Equatable, Sendable {
    let id = UUID()
    let title: String
    let message: String
    let url: URL
}

@Observable
@MainActor
final class GroupViewModel {
    let groupName: String
    let container: AppContainer

    private(set) var groupLoad: Load<GroupBo> = .pending
    private(set) var topics: PagedList<CommunityTopicBo> = PagedList()
    private(set) var isPinned = false
    private(set) var isMuted = false
    private(set) var isMembershipPending = false
    var webFallbackPrompt: GroupWebFallbackPrompt?

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var membershipWriteVersion: UInt64 = 0
    @ObservationIgnored private var groupLoadGeneration: UInt64 = 0
    @ObservationIgnored private var blockedFilter: BlockedUsersFilter!
    @ObservationIgnored private var topicsPager: Pager<CommunityTopicBo, CommunityTopicBo>!

    @ObservationIgnored private var groupLoadTask: Task<Void, Never>?
    @ObservationIgnored private var pinnedObserverTask: Task<Void, Never>?
    @ObservationIgnored private var mutedObserverTask: Task<Void, Never>?

    #if DEBUG
    @ObservationIgnored let isPreviewFixture: Bool
    #endif

    init(groupName: String, container: AppContainer) {
        self.groupName = groupName
        self.container = container
        #if DEBUG
        self.isPreviewFixture = false
        #endif
        configurePager()
    }

    #if DEBUG
    init(
        previewGroup: GroupBo,
        topics: PagedList<CommunityTopicBo> = PagedList(isLoading: false),
        isPinned: Bool = false,
        isMuted: Bool = false,
        container: AppContainer
    ) {
        self.groupName = previewGroup.summary.name
        self.container = container
        self.groupLoad = .ready(previewGroup, fromCache: true)
        self.topics = topics
        self.isPinned = isPinned
        self.isMuted = isMuted
        self.isPreviewFixture = true
        configurePager()
    }
    #endif

    isolated deinit {
        groupLoadTask?.cancel()
        pinnedObserverTask?.cancel()
        mutedObserverTask?.cancel()
    }

    var group: GroupBo? {
        groupLoad.valueOrNil
    }

    var groupWebURL: URL? {
        URL(string: BgmWeb.groupURL(name: groupName))
    }

    // MARK: - 生命周期与数据拉取

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        startLocalObservers()
        loadGroup(quiet: false)
        topicsPager.refresh(keepItems: true)
    }

    func renewSession() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        membershipWriteVersion &+= 1
        isMembershipPending = false
        webFallbackPrompt = nil
        loadGroup(quiet: true)
        topicsPager.resumeAfterSessionChange()
    }

    func refreshGroupQuietly() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        if case .ready = groupLoad {
            loadGroup(quiet: true)
        }
    }

    func reloadTopicsAfterPublish() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        topicsPager.reload(showIndicator: false)
    }

    func refreshAll() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadGroup(quiet: false)
        topicsPager.reload(showIndicator: true) { [weak self] failure in
            guard let self, failure != .sessionChanged, failure != .notLoggedIn else { return }
            self.container.failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.refreshAll() }
            }
        }
        await topicsPager.waitForIdle()
    }

    func retryAll() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadGroup(quiet: false)
        topicsPager.refresh()
    }

    func retryTopicsOnly() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        topicsPager.refresh()
    }

    func loadMoreTopics() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        topicsPager.loadMore()
    }

    // MARK: - 加入/退出、置顶与屏蔽

    func setJoined(_ joined: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !isMembershipPending else { return }
        container.makeLoginGate().run { [weak self] in
            guard let self, let session = self.container.accountSession, session.isAuthenticated else { return }
            self.membershipWriteVersion &+= 1
            let writeVersion = self.membershipWriteVersion
            self.isMembershipPending = true
            let repo = self.container.groupRepository
            let name = self.groupName

            Task { [weak self] in
                do {
                    let outcome = try await repo.setJoined(name: name, joined: joined, expectedSession: session)
                    guard let self, self.container.accountSession == session, self.membershipWriteVersion == writeVersion else { return }
                    self.isMembershipPending = false
                    switch outcome {
                    case .success(let updated):
                        self.membershipWriteVersion &+= 1
                        self.groupLoad = .ready(updated, fromCache: false)
                    case .failed(let failure):
                        if CommunityPresentation.shouldOfferGroupWebFallback(for: failure),
                           let url = self.groupWebURL {
                            self.webFallbackPrompt = GroupWebFallbackPrompt(
                                title: joined ? "请前往网页加入小组" : "请前往网页退出小组",
                                message: failure.userMessage,
                                url: url
                            )
                        } else if failure == .notLoggedIn {
                            self.container.requestLogin()
                        } else if failure != .sessionChanged {
                            self.container.failureNotices.post(failure: failure) { [weak self] in
                                guard let self, self.container.accountSession == session else { return }
                                self.setJoined(joined)
                            }
                        }
                    }
                } catch {
                    guard let self, self.container.accountSession == session, self.membershipWriteVersion == writeVersion else { return }
                    self.isMembershipPending = false
                }
            }
        }
    }

    func setPinned(_ pinned: Bool) {
        #if DEBUG
        if isPreviewFixture {
            isPinned = pinned
            return
        }
        #endif
        guard let session = container.accountSession else { return }
        let repo = container.groupRepository
        let name = groupName
        Task { [weak self] in
            do {
                let outcome = try await repo.setPinned(name: name, pinned: pinned, expectedSession: session)
                guard let self, self.container.accountSession == session else { return }
                if case .failed(let failure) = outcome,
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure) { [weak self] in
                        guard let self, self.container.accountSession == session else { return }
                        self.setPinned(pinned)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    func setMuted(_ muted: Bool) {
        guard let summary = group?.summary else { return }
        #if DEBUG
        if isPreviewFixture {
            isMuted = muted
            return
        }
        #endif
        guard let session = container.accountSession else { return }
        let muteRepo = container.groupMuteRepository
        let name = groupName
        let nowMillis = container.appTime.nowMillis
        Task { [weak self] in
            do {
                let outcome: Outcome<Void> = if muted {
                    try await muteRepo.mute(summary, nowMillis: nowMillis, expectedSession: session)
                } else {
                    try await muteRepo.unmute(name: name, expectedSession: session)
                }
                guard let self, self.container.accountSession == session else { return }
                if case .failed(let failure) = outcome,
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure) { [weak self] in
                        guard let self, self.container.accountSession == session else { return }
                        self.setMuted(muted)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    // MARK: - Private

    private func configurePager() {
        topicsPager = Pager<CommunityTopicBo, CommunityTopicBo>(
            read: { [weak self] in
                self?.topics ?? PagedList()
            },
            write: { [weak self] transform in
                guard let self else { return }
                var copy = self.topics
                transform(&copy)
                self.topics = copy
            },
            idOf: { $0.key },
            present: { [weak self] items in
                guard let self else { return items }
                return self.blockedFilter.visible(items) { $0.author?.id }
            },
            fetchPage: { [weak self] offset in
                guard let self else { return .failed(.unknown) }
                return try await self.fetchTopicsPage(offset: offset)
            }
        )
    }

    private func fetchTopicsPage(offset: Int) async throws -> Outcome<PagedResult<CommunityTopicBo>> {
        let repo = container.groupRepository
        let name = groupName
        return try await blockedFilter.alongside {
            try await repo.getTopics(name: name, offset: offset)
        }
    }

    private func startLocalObservers() {
        pinnedObserverTask?.cancel()
        mutedObserverTask?.cancel()
        isPinned = false
        isMuted = false
        blockedFilter = BlockedUsersFilter(feed: container.blocklistRepository) { [weak self] in
            self?.topicsPager?.represent()
        }
        let groupRepo = container.groupRepository
        let muteRepo = container.groupMuteRepository
        let name = groupName

        pinnedObserverTask = Task { [weak self] in
            let stream = groupRepo.pinned()
            for await load in stream {
                guard let self, !Task.isCancelled else { break }
                if case .ready(let names, _) = load {
                    self.isPinned = names.contains(name)
                }
            }
        }

        mutedObserverTask = Task { [weak self] in
            let stream = muteRepo.observeAll()
            for await load in stream {
                guard let self, !Task.isCancelled else { break }
                if case .ready(let groups, _) = load {
                    self.isMuted = groups.contains(where: { $0.name == name })
                }
            }
        }
    }

    private func loadGroup(quiet: Bool) {
        groupLoadTask?.cancel()
        groupLoadGeneration &+= 1
        let gen = groupLoadGeneration
        let writeVersion = membershipWriteVersion
        let repo = container.groupRepository
        let name = groupName

        if groupLoad.valueOrNil == nil {
            groupLoad = .pending
        }

        groupLoadTask = Task { [weak self] in
            do {
                let outcome = try await repo.getGroup(name: name)
                guard let self, !Task.isCancelled, gen == self.groupLoadGeneration else { return }
                guard writeVersion == self.membershipWriteVersion else { return }
                switch outcome {
                case .success(let detail):
                    self.groupLoad = .ready(detail, fromCache: false)
                case .failed(let failure):
                    if case .ready = self.groupLoad {
                        if !quiet, failure != .sessionChanged, failure != .notLoggedIn {
                            self.container.failureNotices.post(failure: failure) { [weak self] in
                                self?.loadGroup(quiet: false)
                            }
                        }
                    } else {
                        self.groupLoad = .failed(failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }
}
