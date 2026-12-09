import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 圈子主标签状态模型（小组 / 超展开双流 + 我加入的小组 + 屏蔽撤销）

@Observable
@MainActor
final class CircleViewModel {
    let container: AppContainer

    var activeChannel: CircleChannel = .groups
    private(set) var joinedGroupsLoad: Load<[GroupSummaryBo]> = .pending
    private(set) var pinnedGroupNames: [String] = []
    private(set) var mutedGroupNames: Set<String> = []
    private(set) var rakuenFilter: RakuenFilter = .all
    private(set) var groupFeed: PagedList<CommunityTopicBo> = PagedList()
    private(set) var rakuenFeeds: [RakuenFilter: PagedList<CommunityTopicBo>] = Dictionary(
        uniqueKeysWithValues: RakuenFilter.allCases.map { ($0, PagedList()) }
    )
    private(set) var undoMutedGroup: GroupSummaryBo?

    @ObservationIgnored private var groupScope: GroupTopicScope?
    @ObservationIgnored private var groupCursors: [GroupFeedCursor] = [.start]
    @ObservationIgnored private var lastSession: AccountSession?
    @ObservationIgnored private var openedChannels: Set<CircleChannel> = []

    @ObservationIgnored private var blockedFilter: BlockedUsersFilter!
    @ObservationIgnored private var groupPager: Pager<CommunityTopicBo, CommunityTopicBo>!
    @ObservationIgnored private var rakuenPagers: [RakuenFilter: Pager<CommunityTopicBo, CommunityTopicBo>] = [:]

    @ObservationIgnored private var pinnedObserverTask: Task<Void, Never>?
    @ObservationIgnored private var mutedObserverTask: Task<Void, Never>?
    @ObservationIgnored private var joinedGroupsTask: Task<Void, Never>?
    @ObservationIgnored private var joinedLoadGeneration: UInt64 = 0
    @ObservationIgnored private var undoClearTask: Task<Void, Never>?

    private let pageOwnerId: Int?
    private var currentSession: AccountSession? {
        guard let session = container.accountSession, session.userId == pageOwnerId else { return nil }
        return session
    }

    #if DEBUG
    @ObservationIgnored let isPreviewFixture: Bool
    #endif

    init(container: AppContainer) {
        self.container = container
        self.pageOwnerId = container.accountSession?.userId
        #if DEBUG
        self.isPreviewFixture = false
        #endif
        configurePagers()
    }

    #if DEBUG
    init(
        previewContainer: AppContainer,
        activeChannel: CircleChannel = .groups,
        joinedGroups: [GroupSummaryBo] = [],
        pinnedGroupNames: [String] = [],
        groupFeed: PagedList<CommunityTopicBo> = PagedList(isLoading: false),
        rakuenFeeds: [RakuenFilter: PagedList<CommunityTopicBo>] = [:]
    ) {
        self.container = previewContainer
        self.pageOwnerId = previewContainer.accountSession?.userId
        self.isPreviewFixture = true
        self.activeChannel = activeChannel
        self.joinedGroupsLoad = .ready(joinedGroups, fromCache: true)
        self.pinnedGroupNames = pinnedGroupNames
        self.groupFeed = groupFeed
        for (filter, list) in rakuenFeeds {
            self.rakuenFeeds[filter] = list
        }
        configurePagers()
    }
    #endif

    isolated deinit {
        pinnedObserverTask?.cancel()
        mutedObserverTask?.cancel()
        joinedGroupsTask?.cancel()
        undoClearTask?.cancel()
    }

    // MARK: - 派生展示态

    /// 置顶优先排序后的我加入的小组（尚未到位时为 `nil`）。
    var orderedMyGroups: [GroupSummaryBo]? {
        joinedGroupsLoad.valueOrNil.map { pinnedFirst(joined: $0, pinned: pinnedGroupNames) }
    }

    var pinnedGroupNameSet: Set<String> {
        Set(pinnedGroupNames)
    }

    var currentRakuenFeed: PagedList<CommunityTopicBo> {
        rakuenFeeds[rakuenFilter] ?? PagedList()
    }

    func rakuenFeed(for filter: RakuenFilter) -> PagedList<CommunityTopicBo> {
        rakuenFeeds[filter] ?? PagedList()
    }

    // MARK: - 生命周期与频道加载

    private func observeLocalGroups() {
        pinnedObserverTask?.cancel()
        mutedObserverTask?.cancel()
        pinnedGroupNames = []
        mutedGroupNames = []
        blockedFilter = BlockedUsersFilter(feed: container.blocklistRepository) { [weak self] in
            self?.representAll()
        }
        let groupRepo = container.groupRepository
        let muteRepo = container.groupMuteRepository

        pinnedObserverTask = Task { [weak self] in
            let stream = groupRepo.pinned()
            for await load in stream {
                guard let self, !Task.isCancelled else { break }
                switch load {
                case .ready(let names, _):
                    if self.pinnedGroupNames != names {
                        self.pinnedGroupNames = names
                    }
                case .failed(let failure):
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        self.container.failureNotices.post(failure: failure)
                    }
                case .pending:
                    break
                }
            }
        }

        mutedObserverTask = Task { [weak self] in
            let stream = muteRepo.observeAll()
            for await load in stream {
                guard let self, !Task.isCancelled else { break }
                switch load {
                case .ready(let groups, _):
                    let next = Set(groups.map(\.name))
                    if self.mutedGroupNames != next {
                        self.mutedGroupNames = next
                        self.representAll()
                    }
                case .failed(let failure):
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        self.container.failureNotices.post(failure: failure)
                    }
                case .pending:
                    break
                }
            }
        }
    }

    /// 频道首次上屏或会话变化时加载，超展开一次预热全部分类。
    func openChannel(_ channel: CircleChannel) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }

        guard channel != .timeline else { return }
        guard openedChannels.insert(channel).inserted else { return }

        switch channel {
        case .groups:
            groupPager.refresh()
            loadJoinedGroups(quiet: false)
        case .rakuen:
            let current = rakuenFilter
            rakuenPagers[current]?.refresh()
            for (filter, pager) in rakuenPagers where filter != current {
                pager.refresh()
            }
        case .timeline:
            break
        }
    }

    /// 回到圈子页时后台静默同步我加入的小组（应对网页端或小组详情页变更）。
    func refreshJoinedGroupsQuietly() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        guard case .ready = joinedGroupsLoad, lastSession?.isAuthenticated == true else { return }
        loadJoinedGroups(quiet: true)
    }

    /// 显式重试加载已加入小组（供选组发帖面板在首载失败或重新打开时触发，避免被 `openedChannels` 去重挡住）。
    func retryJoinedGroups() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        loadJoinedGroups(quiet: false)
    }

    /// 返回栈销毁时旧页面也可能再次出现，只有创建它的账号可以继续页内请求。
    private func prepareCurrentSession() -> Bool {
        guard let session = currentSession else { return false }
        guard lastSession != session else { return true }
        let isRenewal = lastSession != nil
        lastSession = session
        if isRenewal {
            groupPager.resumeAfterSessionChange()
            for pager in rakuenPagers.values { pager.resumeAfterSessionChange() }
            if openedChannels.contains(.groups) { loadJoinedGroups(quiet: true) }
            dismissUndoBanner()
        } else {
            joinedGroupsLoad = session.isAuthenticated ? .pending : .ready([], fromCache: true)
            observeLocalGroups()
        }
        return true
    }

    /// 发帖成功或遭遇可能已触达服务端的模糊失败后，静默对齐小组信息流与超展开小组帖列表。
    func reloadFeedsAfterPublish() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        groupPager.reload(showIndicator: false)
        for filter in [RakuenFilter.all, .group] {
            if let pager = rakuenPagers[filter], !rakuenFeed(for: filter).items.isEmpty {
                pager.reload(showIndicator: false)
            }
        }
    }

    func selectRakuenFilter(_ filter: RakuenFilter) {
        guard rakuenFilter != filter else { return }
        rakuenFilter = filter
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        if rakuenFeed(for: filter).error != nil {
            rakuenPagers[filter]?.refresh()
        }
    }

    // MARK: - 刷新、重试与翻页

    func refreshGroups() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        loadJoinedGroups(quiet: false)
        groupPager.reload(showIndicator: true) { [weak self] failure in
            guard let self, failure != .sessionChanged, failure != .notLoggedIn else { return }
            self.container.failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.refreshGroups() }
            }
        }
        await groupPager.waitForIdle()
    }

    func retryGroups() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        loadJoinedGroups(quiet: false)
        groupPager.refresh()
    }

    func loadMoreGroups() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        groupPager.loadMore()
    }

    func refreshRakuen(filter: RakuenFilter? = nil) async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        let target = filter ?? rakuenFilter
        guard let pager = rakuenPagers[target] else { return }
        pager.reload(showIndicator: true) { [weak self] failure in
            guard let self, failure != .sessionChanged, failure != .notLoggedIn else { return }
            self.container.failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.refreshRakuen(filter: target) }
            }
        }
        await pager.waitForIdle()
    }

    func retryRakuen(filter: RakuenFilter? = nil) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard prepareCurrentSession() else { return }
        let target = filter ?? rakuenFilter
        rakuenPagers[target]?.refresh()
    }

    func loadMoreRakuen(filter: RakuenFilter? = nil) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let target = filter ?? rakuenFilter
        rakuenPagers[target]?.loadMore()
    }

    // MARK: - 小组置顶与本机屏蔽（带即时撤销条）

    func togglePin(group: GroupSummaryBo) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard let session = currentSession else { return }
        let targetPinned = !pinnedGroupNameSet.contains(group.name)
        setPinned(targetPinned, groupName: group.name, session: session)
    }

    private func setPinned(_ pinned: Bool, groupName: String, session: AccountSession) {
        guard container.accountSession == session else { return }
        let repo = container.groupRepository
        Task { [weak self] in
            do {
                let outcome = try await repo.setPinned(name: groupName, pinned: pinned, expectedSession: session)
                guard let self, self.container.accountSession == session else { return }
                if case .failed(let failure) = outcome,
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure) { [weak self] in
                        self?.setPinned(pinned, groupName: groupName, session: session)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    func muteGroup(_ group: GroupSummaryBo) {
        #if DEBUG
        if isPreviewFixture {
            mutedGroupNames.insert(group.name)
            showUndoBanner(for: group)
            return
        }
        #endif
        guard let session = currentSession else { return }
        let muteRepo = container.groupMuteRepository
        let nowMillis = container.appTime.nowMillis
        Task { [weak self] in
            do {
                let outcome = try await muteRepo.mute(group, nowMillis: nowMillis, expectedSession: session)
                guard let self, self.container.accountSession == session else { return }
                switch outcome {
                case .success:
                    self.showUndoBanner(for: group)
                case .failed(let failure):
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        self.container.failureNotices.post(failure: failure) { [weak self] in
                            guard let self, self.container.accountSession == session else { return }
                            self.muteGroup(group)
                        }
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    func undoLastMute() {
        guard let target = undoMutedGroup else { return }
        dismissUndoBanner()
        #if DEBUG
        if isPreviewFixture {
            mutedGroupNames.remove(target.name)
            return
        }
        #endif
        guard let session = lastSession, container.accountSession == session else { return }
        let muteRepo = container.groupMuteRepository
        Task { [weak self] in
            do {
                let outcome = try await muteRepo.unmute(name: target.name, expectedSession: session)
                guard let self, self.container.accountSession == session else { return }
                if case .failed(let failure) = outcome,
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure)
                }
            } catch {
                // Cancelled
            }
        }
    }

    func dismissUndoBanner() {
        undoClearTask?.cancel()
        undoClearTask = nil
        if undoMutedGroup != nil {
            undoMutedGroup = nil
        }
    }

    // MARK: - Private

    private func configurePagers() {
        groupPager = Pager<CommunityTopicBo, CommunityTopicBo>(
            read: { [weak self] in
                self?.groupFeed ?? PagedList()
            },
            write: { [weak self] transform in
                guard let self else { return }
                var copy = self.groupFeed
                transform(&copy)
                self.groupFeed = copy
            },
            idOf: { $0.key },
            present: { [weak self] topics in
                guard let self else { return topics }
                let joinedFilter: Set<String>? = self.groupScope == .joined ? self.currentJoinedNames : nil
                let scoped = onlyJoinedGroups(topics, joined: joinedFilter)
                return self.shownTopics(scoped)
            },
            fetchPage: { [weak self] position in
                guard let self else { return .failed(.unknown) }
                return try await self.fetchGroupFeedPage(position: position)
            }
        )

        var map: [RakuenFilter: Pager<CommunityTopicBo, CommunityTopicBo>] = [:]
        for filter in RakuenFilter.allCases {
            map[filter] = Pager<CommunityTopicBo, CommunityTopicBo>(
                read: { [weak self] in
                    self?.rakuenFeeds[filter] ?? PagedList()
                },
                write: { [weak self] transform in
                    guard let self else { return }
                    var copy = self.rakuenFeeds[filter] ?? PagedList()
                    transform(&copy)
                    self.rakuenFeeds[filter] = copy
                },
                idOf: { $0.key },
                present: { [weak self] topics in
                    guard let self else { return topics }
                    return self.shownTopics(topics)
                },
                fetchPage: { [weak self] offset in
                    guard let self else { return .failed(.unknown) }
                    return try await self.fetchRakuenPage(filter: filter, offset: offset)
                }
            )
        }
        rakuenPagers = map
    }

    private func fetchGroupFeedPage(position: Int) async throws -> Outcome<PagedResult<CommunityTopicBo>> {
        guard let session = lastSession, currentSession == session else { return .failed(.sessionChanged) }
        let scope: GroupTopicScope? = position > 0 ? groupScope : nil
        let cursor: GroupFeedCursor = position == 0
            ? .start
            : (position < groupCursors.count ? groupCursors[position] : .start)
        let repo = container.communityRepository
        let outcome = try await blockedFilter.alongside {
            try await repo.getGroupFeed(scope: scope, cursor: cursor, expectedSession: session)
        }
        try Task.checkCancellation()
        guard currentSession == session else { return .failed(.sessionChanged) }
        switch outcome {
        case .success(let feed):
            groupScope = feed.scope
            if groupCursors.count > position + 1 {
                groupCursors.removeSubrange((position + 1)...)
            }
            if let nextCursor = feed.next {
                groupCursors.append(nextCursor)
            }
            if feed.failedRuns > 0 {
                container.failureNotices.post(
                    failure: .interrupted,
                    message: "部分小组新帖未能加载"
                )
            }
            return .success(
                PagedResult(
                    items: feed.items,
                    total: 0,
                    nextOffset: feed.next != nil ? position + 1 : nil
                )
            )
        case .failed(let failure):
            return .failed(failure)
        }
    }

    private func fetchRakuenPage(
        filter: RakuenFilter,
        offset: Int
    ) async throws -> Outcome<PagedResult<CommunityTopicBo>> {
        guard let session = lastSession, currentSession == session else { return .failed(.sessionChanged) }
        let repo = container.communityRepository
        let outcome = try await blockedFilter.alongside {
            try await repo.getRakuen(filter: filter, offset: offset, expectedSession: session)
        }
        try Task.checkCancellation()
        guard currentSession == session else { return .failed(.sessionChanged) }
        return outcome
    }

    private func loadJoinedGroups(quiet: Bool) {
        guard let session = lastSession, session.isAuthenticated else {
            joinedGroupsTask?.cancel()
            joinedGroupsTask = nil
            applyJoinedGroupsLoad(.ready([], fromCache: true))
            return
        }
        joinedGroupsTask?.cancel()
        joinedLoadGeneration &+= 1
        let gen = joinedLoadGeneration
        let repo = container.groupRepository

        if !quiet, joinedGroupsLoad.valueOrNil == nil {
            joinedGroupsLoad = .pending
        }

        joinedGroupsTask = Task { [weak self] in
            do {
                let groups = try await repo.getJoinedGroups(expectedSession: session)
                guard let self, !Task.isCancelled, gen == self.joinedLoadGeneration,
                      self.container.accountSession == session else { return }
                self.applyJoinedGroupsLoad(.ready(groups, fromCache: false))
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled, gen == self.joinedLoadGeneration,
                      self.container.accountSession == session else { return }
                let failure = (try? classifyFailure(error)) ?? .unknown
                if case .ready = self.joinedGroupsLoad {
                    if !quiet, failure != .sessionChanged, failure != .notLoggedIn {
                        self.container.failureNotices.post(failure: failure) { [weak self] in
                            self?.loadJoinedGroups(quiet: false)
                        }
                    }
                } else {
                    self.joinedGroupsLoad = .failed(failure)
                }
            }
        }
    }

    private func applyJoinedGroupsLoad(_ load: Load<[GroupSummaryBo]>) {
        let previousNames = currentJoinedNames
        joinedGroupsLoad = load
        let nextNames = currentJoinedNames
        guard nextNames != previousNames else { return }
        if groupFeedNeedsReload(scope: groupScope, previous: previousNames, joined: nextNames) {
            groupPager.refresh()
        } else {
            groupPager.represent()
        }
    }

    private var currentJoinedNames: Set<String>? {
        joinedGroupsLoad.valueOrNil.map { Set($0.map(\.name)) }
    }

    private func shownTopics(_ topics: [CommunityTopicBo]) -> [CommunityTopicBo] {
        let unmuted = withoutMutedGroups(topics, muted: mutedGroupNames)
        return blockedFilter.visible(unmuted) { $0.author?.id }
    }

    private func representAll() {
        groupPager?.represent()
        for pager in rakuenPagers.values {
            pager.represent()
        }
    }

    private func showUndoBanner(for group: GroupSummaryBo) {
        undoClearTask?.cancel()
        undoMutedGroup = group
        undoClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, !Task.isCancelled else { return }
            if self.undoMutedGroup?.name == group.name {
                self.undoMutedGroup = nil
            }
        }
    }

}
