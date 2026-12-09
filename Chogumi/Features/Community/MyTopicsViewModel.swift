import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

// MARK: - 我的帖子状态模型（我发起的 / 我回复的 / 本机草稿）

@Observable
@MainActor
final class MyTopicsViewModel {
    let container: AppContainer

    var selectedTab: MyTopicsTab = .created
    private(set) var lists: [GroupTopicScope: PagedList<CommunityTopicBo>] = [
        .created: PagedList(),
        .replied: PagedList(),
    ]
    private(set) var draftsLoad: Load<[TopicReplyDraft]> = .pending

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var openedScopes: Set<GroupTopicScope> = []
    @ObservationIgnored private var pagers: [GroupTopicScope: Pager<CommunityTopicBo, CommunityTopicBo>] = [:]
    @ObservationIgnored private var draftsObserverTask: Task<Void, Never>?

    #if DEBUG
    @ObservationIgnored let isPreviewFixture: Bool
    #endif

    init(container: AppContainer) {
        self.container = container
        #if DEBUG
        self.isPreviewFixture = false
        #endif
        configurePagers()
    }

    #if DEBUG
    init(
        previewCreated: PagedList<CommunityTopicBo> = PagedList(isLoading: false),
        previewReplied: PagedList<CommunityTopicBo> = PagedList(isLoading: false),
        previewDrafts: [TopicReplyDraft] = [],
        container: AppContainer
    ) {
        self.container = container
        self.isPreviewFixture = true
        self.lists = [
            .created: previewCreated,
            .replied: previewReplied,
        ]
        self.draftsLoad = .ready(previewDrafts, fromCache: true)
        configurePagers()
    }
    #endif

    isolated deinit {
        draftsObserverTask?.cancel()
    }

    func list(for scope: GroupTopicScope) -> PagedList<CommunityTopicBo> {
        lists[scope] ?? PagedList()
    }

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        observeDrafts()
        openTab(selectedTab)
    }

    func renewSession() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        for pager in pagers.values { pager.resumeAfterSessionChange() }
    }

    func selectTab(_ tab: MyTopicsTab) {
        if selectedTab != tab {
            selectedTab = tab
        }
        openTab(tab)
    }

    func openTab(_ tab: MyTopicsTab) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard let scope = tab.groupTopicScope else { return }
        guard openedScopes.insert(scope).inserted else { return }
        pagers[scope]?.refresh()
    }

    func refresh(scope: GroupTopicScope) async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard let pager = pagers[scope] else { return }
        pager.reload(showIndicator: true) { [weak self] failure in
            guard let self, failure != .sessionChanged, failure != .notLoggedIn else { return }
            self.container.failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.refresh(scope: scope) }
            }
        }
        await pager.waitForIdle()
    }

    func retry(scope: GroupTopicScope) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        pagers[scope]?.refresh()
    }

    func loadMore(scope: GroupTopicScope) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        pagers[scope]?.loadMore()
    }

    func retryDrafts() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        observeDrafts()
    }

    func deleteDraft(_ draft: TopicReplyDraft) {
        #if DEBUG
        if isPreviewFixture {
            if case .ready(let existing, let fromCache) = draftsLoad {
                let remaining = existing.filter {
                    !($0.topicType == draft.topicType && $0.topicId == draft.topicId && $0.postId == draft.postId)
                }
                draftsLoad = .ready(remaining, fromCache: fromCache)
            }
            return
        }
        #endif
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        deleteDraft(draft, expectedSession: actionSession)
    }

    private func deleteDraft(_ draft: TopicReplyDraft, expectedSession: AccountSession) {
        let draftRepo = container.draftRepository
        Task { [weak self] in
            do {
                let bound = try await draftRepo.bind(expectedSession: expectedSession)
                switch bound {
                case .success(let owner):
                    let deleted = try await draftRepo.deleteTopicReplyDraft(
                        owner: owner,
                        type: draft.topicType,
                        topicId: draft.topicId,
                        postId: draft.postId
                    )
                    if case .failed(let failure) = deleted,
                       failure != .sessionChanged,
                       failure != .notLoggedIn {
                        self?.container.failureNotices.post(failure: failure) { [weak self] in
                            self?.deleteDraft(draft, expectedSession: expectedSession)
                        }
                    }
                case .failed(let failure):
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        self?.container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    private func configurePagers() {
        let scopes: [GroupTopicScope] = [.created, .replied]
        for scope in scopes {
            pagers[scope] = Pager<CommunityTopicBo, CommunityTopicBo>(
                read: { [weak self] in
                    self?.lists[scope] ?? PagedList()
                },
                write: { [weak self] transform in
                    guard let self else { return }
                    var copy = self.lists[scope] ?? PagedList()
                    transform(&copy)
                    self.lists[scope] = copy
                },
                idOf: { $0.key },
                fetchPage: { [weak self] offset in
                    guard let self else { return .failed(.unknown) }
                    return try await self.fetchMyTopicsPage(scope: scope, offset: offset)
                }
            )
        }
    }

    private func fetchMyTopicsPage(
        scope: GroupTopicScope,
        offset: Int
    ) async throws -> Outcome<PagedResult<CommunityTopicBo>> {
        try await container.communityRepository.getMyTopics(scope: scope, offset: offset)
    }

    private func observeDrafts() {
        draftsObserverTask?.cancel()
        let repo = container.draftRepository
        draftsObserverTask = Task { [weak self] in
            let stream = repo.observeTopicReplyDrafts()
            for await next in stream {
                guard let self, !Task.isCancelled else { break }
                self.draftsLoad = next
            }
        }
    }
}
