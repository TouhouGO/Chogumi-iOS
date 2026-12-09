import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

// MARK: - 全部小组目录状态模型（按成员数排序分页 + 诚实已加入角标）

@Observable
@MainActor
final class AllGroupsViewModel {
    let container: AppContainer

    private(set) var groups: PagedList<GroupSummaryBo> = PagedList()
    private(set) var joinedNames: Set<String> = []

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var pager: Pager<GroupSummaryBo, GroupSummaryBo>!
    @ObservationIgnored private var joinedTask: Task<Void, Never>?

    #if DEBUG
    @ObservationIgnored let isPreviewFixture: Bool
    #endif

    init(container: AppContainer) {
        self.container = container
        #if DEBUG
        self.isPreviewFixture = false
        #endif
        configurePager()
    }

    #if DEBUG
    init(
        previewGroups: PagedList<GroupSummaryBo>,
        joinedNames: Set<String> = [],
        container: AppContainer
    ) {
        self.container = container
        self.groups = previewGroups
        self.joinedNames = joinedNames
        self.isPreviewFixture = true
        configurePager()
    }
    #endif

    isolated deinit {
        joinedTask?.cancel()
    }

    func appear() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        if !hasStarted {
            hasStarted = true
            pager.refresh()
        }
        refreshJoinedNamesQuietly()
    }

    func renewSession() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        pager.resumeAfterSessionChange()
        refreshJoinedNamesQuietly()
    }

    func refreshJoinedNamesQuietly() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        joinedTask?.cancel()
        guard let session = container.accountSession, session.isAuthenticated else {
            joinedNames = []
            return
        }
        let repo = container.groupRepository
        joinedTask = Task { [weak self] in
            if let joined = try? await repo.getJoinedGroups(expectedSession: session) {
                guard let self, !Task.isCancelled, self.container.accountSession == session else { return }
                let next = Set(joined.map(\.name))
                if self.joinedNames != next {
                    self.joinedNames = next
                }
            }
        }
    }

    func refresh() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        refreshJoinedNamesQuietly()
        pager.reload(showIndicator: true) { [weak self] failure in
            guard let self, failure != .sessionChanged, failure != .notLoggedIn else { return }
            self.container.failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.refresh() }
            }
        }
        await pager.waitForIdle()
    }

    func retry() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        pager.refresh()
    }

    func loadMore() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        pager.loadMore()
    }

    private func configurePager() {
        pager = Pager<GroupSummaryBo, GroupSummaryBo>(
            read: { [weak self] in
                self?.groups ?? PagedList()
            },
            write: { [weak self] transform in
                guard let self else { return }
                var copy = self.groups
                transform(&copy)
                self.groups = copy
            },
            idOf: { $0.name },
            fetchPage: { [weak self] offset in
                guard let self else { return .failed(.unknown) }
                return try await self.fetchGroupsPage(offset: offset)
            }
        )
    }

    private func fetchGroupsPage(offset: Int) async throws -> Outcome<PagedResult<GroupSummaryBo>> {
        try await container.groupRepository.getAllGroups(offset: offset)
    }
}
