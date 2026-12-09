import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 共享二级归档页一：目录列表（侧栏「我的目录」与主页「目录」磁贴唯一实现；顶栏原生液态玻璃分段）

@Observable
@MainActor
final class UserIndexesViewModel {
    private(set) var userKey: String
    let container: AppContainer

    var segment: UserIndexesSegment = .created
    private(set) var createdList: PagedList<IndexBo> = PagedList()
    private(set) var collectedList: PagedList<IndexBo> = PagedList()

    var createDraft: IndexEditorDraft?
    private(set) var remainingQuota: Int = indexEditsPerWindow

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var shownSegments: Set<UserIndexesSegment> = []
    @ObservationIgnored private var staleSegments: Set<UserIndexesSegment> = []
    @ObservationIgnored private var createdPager: Pager<IndexBo, IndexBo>?
    @ObservationIgnored private var collectedPager: Pager<IndexBo, IndexBo>?
    @ObservationIgnored private var writesObserverTask: Task<Void, Never>?
    @ObservationIgnored private var createActionTask: Task<Void, Never>?

    init(userKey: String, container: AppContainer) {
        self.userKey = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.container = container
    }

    isolated deinit {
        writesObserverTask?.cancel()
        createActionTask?.cancel()
    }

    var isSelf: Bool {
        guard case .authenticated(let account) = container.sessionState else { return false }
        return userKey.caseInsensitiveCompare(account.username) == .orderedSame
            || Int(userKey) == account.userId
    }

    var activeList: PagedList<IndexBo> {
        segment == .created ? createdList : collectedList
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        observeIndexWrites()
        showIfNeeded(segment)
    }

    func renewSession() {
        createdPager?.resumeAfterSessionChange()
        collectedPager?.resumeAfterSessionChange()
    }

    func handleSessionChange(userKey newUserKey: String) {
        self.userKey = newUserKey.trimmingCharacters(in: .whitespacesAndNewlines)
        writesObserverTask?.cancel()
        writesObserverTask = nil
        createActionTask?.cancel()
        createActionTask = nil
        createDraft = nil
        remainingQuota = indexEditsPerWindow
        createdPager?.clear()
        createdPager = nil
        collectedPager?.clear()
        collectedPager = nil
        createdList = PagedList()
        collectedList = PagedList()
        shownSegments.removeAll()
        staleSegments.removeAll()
        guard hasStarted else { return }
        observeIndexWrites()
        showIfNeeded(segment)
    }

    func handleSegmentChanged() {
        showIfNeeded(segment)
    }

    func refreshActive() async {
        let pager = ensurePager(for: segment)
        shownSegments.insert(segment)
        staleSegments.remove(segment)
        pager.reload(onFailure: { [weak self] failure in
            if failure != .sessionChanged {
                self?.container.failureNotices.post(failure: failure)
            }
        })
        await pager.waitForIdle()
    }

    func retryActive() {
        shownSegments.insert(segment)
        staleSegments.remove(segment)
        ensurePager(for: segment).refresh()
    }

    func loadMoreActive() {
        ensurePager(for: segment).loadMore()
    }

    func openCreateSheet() {
        guard isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            guard let self else { return }
            let expectedSession = self.container.sessionState
            self.createActionTask?.cancel()
            self.createActionTask = Task { [weak self] in
                guard let self else { return }
                self.remainingQuota = await self.container.indexRepository.remainingEditQuota()
                guard !Task.isCancelled, self.container.sessionState == expectedSession, self.isSelf else { return }
                self.createDraft = IndexEditorDraft(title: "", description: "", isPrivate: false)
            }
        }
    }

    func submitCreateIndex(onCreated: @escaping @MainActor (Int) -> Void) {
        guard var draft = createDraft, !draft.isSaving, isSelf else { return }
        let validation = IndexTitleValidation(
            rawTitle: draft.title,
            maxLength: IndexRepository.titleMaxLength,
            isBusy: draft.isSaving
        )
        guard validation.canSubmit else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        draft.isSaving = true
        createDraft = draft
        let expectedSession = actionSession.sessionState
        let repo = container.indexRepository

        createActionTask?.cancel()
        createActionTask = Task { [weak self] in
            do {
                let outcome = try await repo.createIndex(
                    title: draft.title,
                    description: draft.description,
                    isPrivate: draft.isPrivate,
                    expectedSession: actionSession
                )
                guard let self,
                      !Task.isCancelled,
                      self.container.sessionState == expectedSession else { return }
                switch outcome {
                case .success(let createdId):
                    self.createDraft = nil
                    self.segment = .created
                    let pager = self.ensurePager(for: .created)
                    self.shownSegments.insert(.created)
                    self.staleSegments.remove(.created)
                    pager.reload(showIndicator: false)
                    await pager.waitForIdle()
                    guard !Task.isCancelled, self.container.sessionState == expectedSession else { return }
                    onCreated(createdId)
                case .failed(let failure):
                    self.createDraft?.isSaving = false
                    self.remainingQuota = await repo.remainingEditQuota()
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                if let self, self.container.sessionState == expectedSession {
                    self.createDraft?.isSaving = false
                }
            }
        }
    }

    private func showIfNeeded(_ target: UserIndexesSegment) {
        if staleSegments.remove(target) != nil {
            ensurePager(for: target).reload(showIndicator: false)
            return
        }
        guard shownSegments.insert(target).inserted else { return }
        ensurePager(for: target).show(userKey)
    }

    private func ensurePager(for target: UserIndexesSegment) -> Pager<IndexBo, IndexBo> {
        switch target {
        case .created:
            if let existing = createdPager { return existing }
            let repo = container.userRepository
            let key = userKey
            let pager = Pager<IndexBo, IndexBo>(
                read: { [weak self] in
                    self?.createdList ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.createdList
                    mutate(&copy)
                    self.createdList = copy
                },
                idOf: { $0.id },
                fetchPage: { offset in
                    try await repo.getUserIndexesPage(username: key, offset: offset)
                }
            )
            createdPager = pager
            return pager

        case .collected:
            if let existing = collectedPager { return existing }
            let repo = container.userRepository
            let key = userKey
            let pager = Pager<IndexBo, IndexBo>(
                read: { [weak self] in
                    self?.collectedList ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.collectedList
                    mutate(&copy)
                    self.collectedList = copy
                },
                idOf: { $0.id },
                fetchPage: { offset in
                    try await repo.getIndexCollectionsPage(username: key, offset: offset)
                }
            )
            collectedPager = pager
            return pager
        }
    }

    private func observeIndexWrites() {
        writesObserverTask?.cancel()
        let repo = container.indexRepository
        writesObserverTask = Task { [weak self] in
            let stream = await repo.writes()
            var isFirst = true
            for await _ in stream {
                guard let self, !Task.isCancelled else { break }
                if isFirst {
                    isFirst = false
                    continue
                }
                let pager = self.ensurePager(for: self.segment)
                self.shownSegments.insert(self.segment)
                self.staleSegments.remove(self.segment)
                pager.reload(showIndicator: false)
                for other in UserIndexesSegment.allCases where other != self.segment {
                    if self.shownSegments.contains(other) {
                        self.staleSegments.insert(other)
                    }
                }
            }
        }
    }
}

struct UserIndexesScreen: View {
    let userKey: String
    let displayName: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @State private var model: UserIndexesViewModel
    @State private var createSheetSourceID: ChogumiTransitionSourceID?
    @Namespace private var sheetTransitionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var createSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "userIndexes", id: "create")
    }

    init(
        userKey: String,
        displayName: String,
        container: AppContainer,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.displayName = displayName
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: UserIndexesViewModel(userKey: userKey, container: container))
    }

    private var navigationTitleText: String {
        if model.isSelf {
            return "我的目录"
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "目录" : "\(trimmed) 的目录"
    }

    var body: some View {
        let list = model.activeList

        ZStack {
            contentBody(list: list)
                .id(model.segment)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: model.segment
        )
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: navigationTitleText))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(
                    "目录分类",
                    selection: $model.segment.animation(
                        ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                    )
                ) {
                    ForEach(UserIndexesSegment.allCases) { seg in
                        Text(verbatim: seg.title).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .chogumiNavigationSegmentedPicker(width: ProfileLayoutMetrics.navSegmentedWidth)
            }
            .sharedBackgroundVisibility(.hidden)

            if model.isSelf {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        createSheetSourceID = createSourceID
                        model.openCreateSheet()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text(verbatim: "新建目录"))
                }
                .chogumiSheetZoomSource(id: createSourceID, in: sheetTransitionNamespace)
            }
        }
            .sheet(
                item: $model.createDraft,
                onDismiss: {
                    createSheetSourceID = nil
                }
            ) { initialDraft in
                IndexEditorSheet(
                    draft: Binding.chogumiUnwrapped($model.createDraft, fallback: initialDraft),
                    remainingQuota: model.remainingQuota,
                    navigationTitle: "新建目录",
                    onSave: {
                        model.submitCreateIndex { createdId in
                            navigation.onOpenIndex(createdId)
                        }
                    },
                    onCancel: {
                        model.createDraft = nil
                    }
                )
                .interactiveDismissDisabled(model.createDraft?.isSaving == true)
                .chogumiAnchoredSheetTransition(
                    sourceID: createSheetSourceID,
                    in: sheetTransitionNamespace
                )
            }
            .task(id: userKey) {
                model.startIfNeeded()
            }
            .onChange(of: container.accountSession) { previous, current in
                if let current, previous?.userId == current.userId { model.renewSession() }
            }
            .onChange(of: userKey) { _, newKey in
                model.handleSessionChange(userKey: newKey)
            }
            .onChange(of: model.segment) { _, _ in
                model.handleSegmentChanged()
            }
    }

    @ViewBuilder
    private func contentBody(list: PagedList<IndexBo>) -> some View {
        let emptyAction: (@MainActor () -> Void)? = (model.isSelf && model.segment == .created)
            ? { @MainActor in
                createSheetSourceID = nil
                model.openCreateSheet()
            }
            : nil
        ChogumiPagedListPage(
            list: list, onRefresh: { await model.refreshActive() },
            onRetry: model.retryActive,
            onLoadMore: model.loadMoreActive
        ) {
            archiveListSkeleton
        } empty: {
            EmptyWireframeView(
                style: .list,
                title: model.segment == .created ? "还没有创建的目录" : "还没有收藏的目录",
                message: model.segment == .created
                    ? "把喜欢的作品、角色或话题整理成专属目录，随时分享与重温。"
                    : "浏览他人目录并点击收藏后会保存在这里。",
                actionTitle: emptyAction != nil ? "新建目录" : nil,
                action: emptyAction
            )
        } rows: { items in
            ForEach(items.enumerated(), id: \.element.id) { idx, item in
                if idx > 0 {
                    ChogumiFeatheredDivider(
                        leadingInset: ChogumiSpacing.md,
                        trailingInset: ChogumiSpacing.md
                    )
                }
                indexRow(item)
            }
        }
    }

    private func indexRow(_ item: IndexBo) -> some View {
        let countText = item.total > 0 ? "收录 \(String(item.total)) 项" : "暂无收录"
        let subtitle: String = if model.segment == .collected,
                                  let creator = item.creator,
                                  !creator.displayName.isEmpty {
            "\(creator.displayName)  \(countText)"
        } else {
            countText
        }
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: item.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return Button {
            navigation.onOpenIndex(item.id)
        } label: {
            ChogumiEditorialCornerRow(
                title: item.title,
                subtitle: subtitle,
                trailingDate: timeText,
                hasTopTrailing: item.isPrivate
            ) {
                if item.isPrivate {
                    Image(systemName: "lock.fill")
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .accessibilityLabel(Text(verbatim: "仅自己可见"))
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 共享二级归档页二：收藏角色与人物（侧栏「收藏角色」与主页共用；顶栏原生液态玻璃分段）

struct UserMonoCollectionsScreen: View {
    let userKey: String
    let displayName: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @State private var model: UserCollectionsViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        userKey: String,
        displayName: String,
        container: AppContainer,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.displayName = displayName
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: UserCollectionsViewModel(
            userKey: userKey, initialDomain: .character, container: container, isMonoOnly: true
        ))
    }

    private var navigationTitleText: String {
        if model.isSelf {
            return "角色与人物"
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "角色与人物" : "\(trimmed) 的角色与人物"
    }

    private var segment: Binding<UserMonoSegment> {
        Binding(
            get: { model.selectedDomain == .person ? .person : .character },
            set: { model.selectDomain($0 == .person ? .person : .character) }
        )
    }

    var body: some View {
        ZStack {
            ProfileMonoCollectionsGrid(
                model: model, navigation: navigation, surface: "userArchives", topSpacing: ChogumiSpacing.sm
            )
            .id(model.selectedDomain)
            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: model.selectedDomain
        )
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: navigationTitleText))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(
                    "收藏分类",
                    selection: segment.animation(
                        ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                    )
                ) {
                    ForEach(UserMonoSegment.allCases) { seg in
                        Text(verbatim: seg.title).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .chogumiNavigationSegmentedPicker(width: ProfileLayoutMetrics.navSegmentedWidth)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .task(id: userKey) {
            model.startIfNeeded()
        }
        .onChange(of: container.accountSession) { previous, current in
            if let current, previous?.userId == current.userId { model.renewSession() }
        }
        .onChange(of: userKey) { _, newKey in
            model.handleSessionChange(userKey: newKey)
        }
    }
}

// MARK: - 共享二级归档页三：好友（关注 / 粉丝；顶栏原生液态玻璃分段 + ChogumiPersonGridItem）

@Observable
@MainActor
final class UserFriendsViewModel {
    private(set) var userKey: String
    let container: AppContainer

    var segment: UserFriendsSegment = .following
    private(set) var following: PagedList<UserBo> = PagedList()
    private(set) var followers: PagedList<UserBo> = PagedList()
    private(set) var myFriends: Friends = .none

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var shownSegments: Set<UserFriendsSegment> = []
    @ObservationIgnored private var followingPager: Pager<UserBo, UserBo>?
    @ObservationIgnored private var followersPager: Pager<UserBo, UserBo>?
    @ObservationIgnored private var friendsStreamTask: Task<Void, Never>?

    init(userKey: String, container: AppContainer) {
        self.userKey = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.container = container
    }

    isolated deinit {
        friendsStreamTask?.cancel()
    }

    var isSelf: Bool {
        guard case .authenticated(let account) = container.sessionState else { return false }
        return userKey.caseInsensitiveCompare(account.username) == .orderedSame
            || Int(userKey) == account.userId
    }

    var activeList: PagedList<UserBo> {
        segment == .following ? following : followers
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        observeMyFriends()
        showIfNeeded(segment)
    }

    func renewSession() {
        followingPager?.resumeAfterSessionChange()
        followersPager?.resumeAfterSessionChange()
    }

    func handleSessionChange(userKey newUserKey: String) {
        self.userKey = newUserKey.trimmingCharacters(in: .whitespacesAndNewlines)
        friendsStreamTask?.cancel()
        friendsStreamTask = nil
        followingPager?.clear()
        followingPager = nil
        followersPager?.clear()
        followersPager = nil
        following = PagedList()
        followers = PagedList()
        myFriends = .none
        shownSegments.removeAll()
        guard hasStarted else { return }
        observeMyFriends()
        showIfNeeded(segment)
    }

    func handleSegmentChanged() {
        showIfNeeded(segment)
    }

    func refreshActive() async {
        let pager = ensurePager(for: segment)
        shownSegments.insert(segment)
        pager.reload(onFailure: { [weak self] failure in
            if failure != .sessionChanged { self?.container.failureNotices.post(failure: failure) }
        })
        await pager.waitForIdle()
    }

    func retryActive() {
        shownSegments.insert(segment)
        ensurePager(for: segment).refresh()
    }

    func loadMoreActive() {
        ensurePager(for: segment).loadMore()
    }

    private func observeMyFriends() {
        friendsStreamTask?.cancel()
        let repo = container.userRepository
        friendsStreamTask = Task { [weak self] in
            let stream = repo.friendsChanges()
            var previousFriends: Friends?
            for await next in stream {
                guard let self, !Task.isCancelled else { break }
                let previous = previousFriends
                previousFriends = next
                self.myFriends = next

                guard let previous, previous != next, self.isSelf else { continue }
                let removedIds = previous.ids.subtracting(next.ids)
                let addedIds = next.ids.subtracting(previous.ids)
                if !removedIds.isEmpty, let pager = self.followingPager {
                    pager.edit { items in
                        items.filter { !removedIds.contains($0.id) }
                    }
                }
                if (!removedIds.isEmpty || !addedIds.isEmpty), self.shownSegments.contains(.following) {
                    self.ensurePager(for: .following).reload(showIndicator: false)
                }
            }
        }
    }

    private func showIfNeeded(_ target: UserFriendsSegment) {
        guard shownSegments.insert(target).inserted else { return }
        ensurePager(for: target).show(userKey)
    }

    private func ensurePager(for target: UserFriendsSegment) -> Pager<UserBo, UserBo> {
        switch target {
        case .following:
            if let existing = followingPager { return existing }
            let repo = container.userRepository
            let key = userKey
            let pager = Pager<UserBo, UserBo>(
                read: { [weak self] in
                    self?.following ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.following
                    mutate(&copy)
                    self.following = copy
                },
                idOf: { $0.id },
                fetchPage: { offset in
                    try await repo.getFriendsPage(username: key, offset: offset)
                }
            )
            followingPager = pager
            return pager

        case .followers:
            if let existing = followersPager { return existing }
            let repo = container.userRepository
            let key = userKey
            let pager = Pager<UserBo, UserBo>(
                read: { [weak self] in
                    self?.followers ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.followers
                    mutate(&copy)
                    self.followers = copy
                },
                idOf: { $0.id },
                fetchPage: { offset in
                    try await repo.getFollowersPage(username: key, offset: offset)
                }
            )
            followersPager = pager
            return pager
        }
    }
}

struct UserFriendsScreen: View {
    let userKey: String
    let displayName: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @State private var model: UserFriendsViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        userKey: String,
        displayName: String,
        container: AppContainer,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.displayName = displayName
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: UserFriendsViewModel(userKey: userKey, container: container))
    }

    private var navigationTitleText: String {
        if model.isSelf {
            return "我的好友"
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "好友" : "\(trimmed) 的好友"
    }

    var body: some View {
        let list = model.activeList

        ZStack {
            contentBody(list: list)
                .id(model.segment)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: model.segment
        )
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: navigationTitleText))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(
                    "好友关系",
                    selection: $model.segment.animation(
                        ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                    )
                ) {
                    ForEach(UserFriendsSegment.allCases) { seg in
                        Text(verbatim: seg.title(isSelf: model.isSelf)).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .chogumiNavigationSegmentedPicker(width: ProfileLayoutMetrics.navSegmentedWidth)
            }
            .sharedBackgroundVisibility(.hidden)
        }
            .task(id: userKey) {
                model.startIfNeeded()
            }
            .onChange(of: container.accountSession) { previous, current in
                if let current, previous?.userId == current.userId { model.renewSession() }
            }
            .onChange(of: userKey) { _, newKey in
                model.handleSessionChange(userKey: newKey)
            }
            .onChange(of: model.segment) { _, _ in
                model.handleSegmentChanged()
            }
    }

    @ViewBuilder
    private func contentBody(list: PagedList<UserBo>) -> some View {
        ChogumiPagedListPage(
            list: list, onRefresh: { await model.refreshActive() },
            onRetry: model.retryActive,
            onLoadMore: model.loadMoreActive
        ) {
            profilePersonGridSkeleton(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
        } empty: {
            EmptyWireframeView(
                style: .grid,
                title: model.segment == .following ? "还没有关注的好友" : "还没有关注者",
                message: model.segment == .following ? "在他人主页点击「加为好友」后会显示在这里。" : "被其他同好关注后会显示在这里。"
            )
        } rows: { items in
            profilePersonGrid(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize) { avatarSize in
                ForEach(items) { person in
                    let showFriendBadge = !(model.isSelf && model.segment == .following)
                        && model.myFriends.includes(person.id)
                    ChogumiPersonGridItem(
                        avatarURL: person.avatarURL,
                        displayName: person.displayName,
                        seed: person.id,
                        avatarSize: avatarSize,
                        isFriend: showFriendBadge,
                        features: container.resolvedFeatures
                    ) {
                        let targetKey = userKeyOf(username: person.username, uid: person.id)
                        navigation.onOpenUser(targetKey)
                    }
                }
            }
        }
    }
}

// MARK: - 共享二级归档页四：个人日志列表（侧栏「个人日志」与主页「日志」磁贴唯一实现）

@Observable
@MainActor
final class UserBlogsViewModel {
    private(set) var userKey: String
    let container: AppContainer

    private(set) var blogs: PagedList<SlimBlogBo> = PagedList()
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var blogsPager: Pager<SlimBlogBo, SlimBlogBo>?

    init(userKey: String, container: AppContainer) {
        self.userKey = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.container = container
    }

    var isSelf: Bool {
        guard case .authenticated(let account) = container.sessionState else { return false }
        return userKey.caseInsensitiveCompare(account.username) == .orderedSame
            || Int(userKey) == account.userId
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        ensurePager().show(userKey)
    }

    func renewSession() {
        blogsPager?.resumeAfterSessionChange()
    }

    func handleSessionChange(userKey newUserKey: String) {
        self.userKey = newUserKey.trimmingCharacters(in: .whitespacesAndNewlines)
        blogsPager?.clear()
        blogsPager = nil
        blogs = PagedList()
        guard hasStarted else { return }
        ensurePager().show(self.userKey)
    }

    func refresh() async {
        let pager = ensurePager()
        pager.reload(onFailure: { [weak self] failure in
            if failure != .sessionChanged { self?.container.failureNotices.post(failure: failure) }
        })
        await pager.waitForIdle()
    }

    func retry() {
        ensurePager().refresh()
    }

    func loadMore() {
        ensurePager().loadMore()
    }

    private func ensurePager() -> Pager<SlimBlogBo, SlimBlogBo> {
        if let existing = blogsPager { return existing }
        let repo = container.userRepository
        let key = userKey
        let pager = Pager<SlimBlogBo, SlimBlogBo>(
            read: { [weak self] in
                self?.blogs ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.blogs
                mutate(&copy)
                self.blogs = copy
            },
            idOf: { $0.id },
            fetchPage: { offset in
                try await repo.getUserBlogsPage(username: key, offset: offset)
            }
        )
        blogsPager = pager
        return pager
    }
}

struct UserBlogsScreen: View {
    let userKey: String
    let displayName: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @State private var model: UserBlogsViewModel

    init(
        userKey: String,
        displayName: String,
        container: AppContainer,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.displayName = displayName
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: UserBlogsViewModel(userKey: userKey, container: container))
    }

    private var navigationTitleText: String {
        if model.isSelf {
            return "个人日志"
        }
        return displayName.isEmpty ? "日志" : "\(displayName) 的日志"
    }

    var body: some View {
        let list = model.blogs

        bodyContent(list: list)
            .navigationTitle(Text(verbatim: navigationTitleText))
            .navigationBarTitleDisplayMode(.inline)
            .task(id: userKey) {
                model.startIfNeeded()
            }
            .onChange(of: container.accountSession) { previous, current in
                if let current, previous?.userId == current.userId { model.renewSession() }
            }
            .onChange(of: userKey) { _, newKey in
                model.handleSessionChange(userKey: newKey)
            }
    }

    @ViewBuilder
    private func bodyContent(list: PagedList<SlimBlogBo>) -> some View {
        ChogumiPagedListPage(
            list: list, onRefresh: { await model.refresh() },
            onRetry: model.retry,
            onLoadMore: model.loadMore
        ) {
            archiveListSkeleton
        } empty: {
            EmptyWireframeView(
                style: .list, title: "还没有发布日志",
                message: "在 bgm.tv 撰写长评或随笔日志后会显示在这里。"
            )
        } rows: { items in
            ForEach(items.enumerated(), id: \.element.id) { idx, blog in
                if idx > 0 {
                    ChogumiFeatheredDivider(
                        leadingInset: ChogumiSpacing.md,
                        trailingInset: ChogumiSpacing.md
                    )
                }
                blogRow(blog)
            }
        }
    }

    private func blogRow(_ blog: SlimBlogBo) -> some View {
        let trimmedSummary = blog.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: blog.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return Button {
            navigation.onOpenBlog(blog.id, nil)
        } label: {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Text(verbatim: blog.title)
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !trimmedSummary.isEmpty {
                    Text(verbatim: trimmedSummary)
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.sm) {
                    if !timeText.isEmpty {
                        Text(verbatim: timeText)
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: ChogumiSpacing.xs)

                    ChogumiPostReplyCountLabel(count: blog.replies)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 共享归档网格/骨架/分页底栏辅助

func profilePersonGrid<Content: View>(
    isAccessibilitySize: Bool,
    topSpacing: CGFloat = ChogumiSpacing.sm,
    @ViewBuilder content: @escaping (CGFloat) -> Content
) -> some View {
    let columnsCount = ChogumiPersonGridLayout.columnCount(
        forAvailableWidth: ChogumiPersonGridMetrics.defaultViewportWidth,
        isAccessibilitySize: isAccessibilitySize
    )
    let avatarSize = ChogumiPersonGridLayout.avatarDiameter(forColumnCount: columnsCount)
    let columns = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiPersonGridMetrics.horizontalSpacing, alignment: .top),
        count: columnsCount
    )
    return LazyVGrid(columns: columns, spacing: ChogumiPersonGridMetrics.verticalSpacing) {
        content(avatarSize)
    }
    .padding(.horizontal, ChogumiSpacing.md)
    .padding(.top, topSpacing)
}

func profilePersonGridSkeleton(isAccessibilitySize: Bool, topSpacing: CGFloat = ChogumiSpacing.sm) -> some View {
    profilePersonGrid(isAccessibilitySize: isAccessibilitySize, topSpacing: topSpacing) { avatarSize in
        ForEach(0..<ChogumiPersonGridMetrics.skeletonItemCount, id: \.self) { _ in
            ChogumiPersonGridItemSkeleton(avatarSize: avatarSize)
        }
    }
    .accessibilityHidden(true)
}

private var archiveListSkeleton: some View {
    VStack(alignment: .leading, spacing: 0) {
        ForEach(0..<6, id: \.self) { idx in
            if idx > 0 {
                ChogumiFeatheredDivider(leadingInset: ChogumiSpacing.md, trailingInset: ChogumiSpacing.md)
            }
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Capsule().fill(ChogumiColors.skeletonFill).frame(maxWidth: .infinity).frame(height: 16)
                Capsule().fill(ChogumiColors.skeletonFill.opacity(0.7)).frame(width: 220, height: 13)
                Capsule().fill(ChogumiColors.skeletonFill.opacity(0.5)).frame(width: 120, height: 11)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
        }
    }
    .accessibilityHidden(true)
}
