import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 用户收藏二级页（左侧单枚原生玻璃 Menu 切 7 域 + 同行无框五态文字切签 + 3 列纯海报网格 / 56×75pt 无框编辑列表）

@Observable
@MainActor
final class UserCollectionsViewModel {
    private nonisolated struct OtherCollectionsPartitionKey: Hashable, Sendable {
        let subjectType: SubjectType
        let status: CollectionType
    }

    private nonisolated struct OtherShelfKey: Hashable, Sendable {
        let username: String
        let subjectType: SubjectType
        let status: CollectionType
    }

    private(set) var userKey: String
    let container: AppContainer
    let markOrigin = MarkOrigin()
    private let isMonoOnly: Bool

    private(set) var selectedDomain: ProfileShelfDomain
    var selectedStatus: CollectionType = .done

    private(set) var ownerUser: UserBo?
    private(set) var ownCollectionsLoad: Load<[UserCollectionBo]> = .pending
    private(set) var ownLocalMutationVersion: UInt64 = 0
    private(set) var otherCollections: PagedList<UserCollectionBo> = PagedList()
    private(set) var characters: PagedList<RelatedCharacterBo> = PagedList()
    private(set) var persons: PagedList<RelatedPersonBo> = PagedList()
    private(set) var viewerMarks = CollectionMarks()
    private(set) var expandedCommentSubjectIds: Set<Int> = []

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var ownLoadGeneration: UInt64 = 0
    @ObservationIgnored private var ownMemoGeneration: UInt64 = 0
    @ObservationIgnored private var isLoadingOwnPartition = false
    private var ownPartitionMemo: [OtherCollectionsPartitionKey: [UserCollectionBo]] = [:]
    private var confirmedOwnPartitions: Set<OtherCollectionsPartitionKey> = []
    @ObservationIgnored private var ownTask: Task<Void, Never>?
    @ObservationIgnored private var ownWarmTask: Task<Void, Never>?
    @ObservationIgnored private var userTask: Task<Void, Never>?
    @ObservationIgnored private var viewerSyncTask: Task<Void, Never>?
    @ObservationIgnored private var localChangesTask: Task<Void, Never>?
    @ObservationIgnored private var monoChangesTask: Task<Void, Never>?
    @ObservationIgnored private var shownMonoDomains: Set<MonoType> = []
    @ObservationIgnored private var activeOtherKey: OtherShelfKey?
    @ObservationIgnored private var otherCollectionsPager: Pager<UserCollectionBo, UserCollectionBo>?
    @ObservationIgnored private var charactersPager: Pager<RelatedCharacterBo, RelatedCharacterBo>?
    @ObservationIgnored private var personsPager: Pager<RelatedPersonBo, RelatedPersonBo>?

    init(
        userKey: String,
        initialDomain: ProfileShelfDomain = .subject(.anime),
        container: AppContainer,
        isMonoOnly: Bool = false
    ) {
        self.isMonoOnly = isMonoOnly
        self.userKey = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.selectedDomain = initialDomain
        self.container = container
    }

    isolated deinit {
        ownTask?.cancel()
        ownWarmTask?.cancel()
        userTask?.cancel()
        viewerSyncTask?.cancel()
        localChangesTask?.cancel()
        monoChangesTask?.cancel()
    }

    var isSelf: Bool {
        guard let account = container.accountSession, account.isAuthenticated, let username = account.username else {
            return false
        }
        return userKey.caseInsensitiveCompare(username) == .orderedSame || Int(userKey) == account.userId
    }

    var effectiveUsername: String {
        let loaded = ownerUser?.username.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return loaded.isEmpty ? userKey : loaded
    }

    var features: AppFeatures {
        container.resolvedFeatures
    }

    var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    var showListComments: Bool {
        (container.preferences ?? AppPreferencesSnapshot()).showListComments
    }

    func toggleCommentExpanded(subjectId: Int) {
        if expandedCommentSubjectIds.contains(subjectId) {
            expandedCommentSubjectIds.remove(subjectId)
        } else {
            expandedCommentSubjectIds.insert(subjectId)
        }
    }

    func collapseComment(subjectId: Int) {
        expandedCommentSubjectIds.remove(subjectId)
    }

    func statusCount(for status: CollectionType) -> Int {
        guard case .subject(let type) = selectedDomain else { return 0 }
        let key = OtherCollectionsPartitionKey(subjectType: type, status: status)
        if isSelf, confirmedOwnPartitions.contains(key) {
            if status == selectedStatus, let loadedItems = ownCollectionsLoad.valueOrNil {
                return loadedItems.count
            }
            if let memoItems = ownPartitionMemo[key] {
                return memoItems.count
            }
        }
        return ownerUser?.count(of: type, status: status) ?? 0
    }

    func viewerCollectionType(for subjectId: Int) -> CollectionType? {
        if let pending = viewerMarks.pending(for: subjectId) {
            return pending.type
        }
        return viewerMarks.types[subjectId]
    }

    func hasPendingMark(for subjectId: Int) -> Bool {
        viewerMarks.pending(for: subjectId) != nil
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        observeMonoCollectionChanges()
        if !isMonoOnly {
            loadOwnerCounts(refresh: false)
            observeViewerCollectionChanges()
            observeLocalCollectionChanges()
            scheduleWarmAllOwnPartitionsIfNeeded()
        }
        showActiveDomain(forceRefresh: false)
    }

    func selectDomain(_ domain: ProfileShelfDomain) {
        guard selectedDomain != domain else { return }
        selectedDomain = domain
        if case .subject(let subjectType) = domain {
            if isSelf {
                let currentKey = OtherCollectionsPartitionKey(subjectType: subjectType, status: selectedStatus)
                let currentCount = (confirmedOwnPartitions.contains(currentKey) ? ownPartitionMemo[currentKey]?.count : nil)
                    ?? ownerUser?.count(of: subjectType, status: selectedStatus)
                    ?? 0
                if currentCount == 0 {
                    let preferred: [CollectionType] = [.done, .doing, .wish, .onHold, .dropped]
                    if let nonEmpty = preferred.first(where: { status in
                        let key = OtherCollectionsPartitionKey(subjectType: subjectType, status: status)
                        let count = (confirmedOwnPartitions.contains(key) ? ownPartitionMemo[key]?.count : nil)
                            ?? ownerUser?.count(of: subjectType, status: status)
                            ?? 0
                        return count > 0
                    }) {
                        selectedStatus = nonEmpty
                    }
                }
            } else if let ownerUser {
                // 若当前选中状态在新域计数为 0，则自动落到有内容的首个状态（优先 看过 / 在看）。
                if ownerUser.count(of: subjectType, status: selectedStatus) == 0 {
                    let preferred: [CollectionType] = [.done, .doing, .wish, .onHold, .dropped]
                    if let nonEmpty = preferred.first(where: { ownerUser.count(of: subjectType, status: $0) > 0 }) {
                        selectedStatus = nonEmpty
                    }
                }
            }
        }
        showActiveDomain(forceRefresh: false)
    }

    func selectStatus(_ status: CollectionType) {
        guard selectedStatus != status else { return }
        selectedStatus = status
        showActiveDomain(forceRefresh: false)
    }

    func refreshActive() async {
        loadOwnerCounts(refresh: true)
        switch selectedDomain {
        case .subject(let subjectType):
            if isSelf {
                await performOwnReload(
                    subjectType: subjectType,
                    status: selectedStatus,
                    refresh: true,
                    keepExisting: true
                )
            } else {
                let pager = ensureOtherCollectionsPager()
                activeOtherKey = OtherShelfKey(
                    username: effectiveUsername,
                    subjectType: subjectType,
                    status: selectedStatus
                )
                pager.reload(onFailure: { [weak self] failure in
                    self?.reportReloadFailure(failure)
                })
                await pager.waitForIdle()
            }
        case .character:
            shownMonoDomains.insert(.character)
            let pager = ensureCharactersPager()
            pager.reload(onFailure: { [weak self] failure in
                self?.reportReloadFailure(failure)
            })
            await pager.waitForIdle()
        case .person:
            shownMonoDomains.insert(.person)
            let pager = ensurePersonsPager()
            pager.reload(onFailure: { [weak self] failure in
                self?.reportReloadFailure(failure)
            })
            await pager.waitForIdle()
        }
    }

    func retryActive() {
        switch selectedDomain {
        case .subject(let subjectType):
            if isSelf {
                loadOwnPartition(subjectType: subjectType, status: selectedStatus, refresh: true)
            } else {
                activeOtherKey = OtherShelfKey(
                    username: effectiveUsername,
                    subjectType: subjectType,
                    status: selectedStatus
                )
                ensureOtherCollectionsPager().refresh()
            }
        case .character:
            shownMonoDomains.insert(.character)
            ensureCharactersPager().refresh()
        case .person:
            shownMonoDomains.insert(.person)
            ensurePersonsPager().refresh()
        }
    }

    func loadMoreActive() {
        switch selectedDomain {
        case .subject:
            guard !isSelf else { return }
            ensureOtherCollectionsPager().loadMore()
        case .character:
            ensureCharactersPager().loadMore()
        case .person:
            ensurePersonsPager().loadMore()
        }
    }

    func loadMore(for expectedDomain: ProfileShelfDomain, expectedStatus: CollectionType?) {
        guard selectedDomain == expectedDomain else { return }
        if let expectedStatus, selectedStatus != expectedStatus {
            return
        }
        loadMoreActive()
    }

    func renewSession() {
        guard hasStarted else { return }
        otherCollectionsPager?.resumeAfterSessionChange()
        charactersPager?.resumeAfterSessionChange()
        personsPager?.resumeAfterSessionChange()
        if !isMonoOnly, ownerUser == nil { loadOwnerCounts(refresh: false) }
        if isSelf, case .subject(let type) = selectedDomain,
           isLoadingOwnPartition || ownCollectionsLoad.valueOrNil == nil {
            loadOwnPartition(subjectType: type, status: selectedStatus, refresh: true)
        }
    }

    func handleSessionChange(userKey newUserKey: String? = nil) {
        if let newUserKey {
            self.userKey = newUserKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard hasStarted else { return }
        ownTask?.cancel()
        ownTask = nil
        ownWarmTask?.cancel()
        ownWarmTask = nil
        ownLoadGeneration &+= 1
        ownMemoGeneration &+= 1
        isLoadingOwnPartition = false
        ownPartitionMemo.removeAll()
        confirmedOwnPartitions.removeAll()
        userTask?.cancel()
        userTask = nil
        ownerUser = nil
        ownCollectionsLoad = .pending
        activeOtherKey = nil
        otherCollectionsPager?.clear()
        otherCollectionsPager = nil
        charactersPager?.clear()
        charactersPager = nil
        personsPager?.clear()
        personsPager = nil
        shownMonoDomains.removeAll()
        expandedCommentSubjectIds.removeAll()
        otherCollections = PagedList()
        characters = PagedList()
        persons = PagedList()
        expandedCommentSubjectIds.removeAll()
        loadOwnerCounts(refresh: true)
        scheduleWarmAllOwnPartitionsIfNeeded()
        showActiveDomain(forceRefresh: true)
    }

    // MARK: - 加载编排与本地订阅

    private func loadOwnerCounts(refresh: Bool) {
        guard !isMonoOnly else { return }
        userTask?.cancel()
        let repo = container.userRepository
        let targetIsSelf = isSelf
        let key = userKey
        userTask = Task { [weak self] in
            let stream: AsyncStream<Load<UserBo>> = if targetIsSelf {
                await repo.getMe(refresh: refresh)
            } else {
                await repo.getUser(username: key, refresh: refresh)
            }
            for await next in stream {
                guard let self, !Task.isCancelled else { break }
                if case .ready(let loaded, _) = next {
                    self.ownerUser = loaded
                }
            }
        }
    }

    private func observeViewerCollectionChanges() {
        viewerSyncTask?.cancel()
        let coordinator = container.collectionMarkCoordinator
        viewerSyncTask = Task { [weak self] in
            let stream = coordinator.observeMarks()
            for await next in stream {
                guard let self, !Task.isCancelled else { break }
                self.viewerMarks = next
            }
        }
    }

    /// 订阅本地收藏写入广播：通过长按菜单或收藏编辑弹窗修改/移除收藏后，本人网格立即从本地库重读生效（绝不反向触发网络刷新循环）。
    private func observeLocalCollectionChanges() {
        localChangesTask?.cancel()
        let store = container.collectionStore
        localChangesTask = Task { [weak self] in
            let stream = store.observeLocalChanges()
            for await _ in stream {
                guard let self, !Task.isCancelled else { break }
                guard self.isSelf, !self.isLoadingOwnPartition else { continue }
                if case .subject(let subjectType) = self.selectedDomain {
                    await self.reloadOwnFromLocalCache(
                        subjectType: subjectType,
                        status: self.selectedStatus
                    )
                } else {
                    await self.warmOwnPartitionsFromLocalCache(for: SubjectType.contentDomains)
                }
                self.loadOwnerCounts(refresh: true)
            }
        }
    }

    private func scheduleWarmAllOwnPartitionsIfNeeded() {
        ownWarmTask?.cancel()
        guard !isMonoOnly, isSelf else { return }
        let orderedDomains: [SubjectType]
        if case .subject(let activeType) = selectedDomain {
            orderedDomains = [activeType] + SubjectType.contentDomains.filter { $0 != activeType }
        } else {
            orderedDomains = SubjectType.contentDomains
        }
        ownWarmTask = Task { [weak self] in
            await self?.warmOwnPartitionsFromLocalCache(for: orderedDomains)
        }
    }

    private func syncedStatuses(
        for subjectType: SubjectType,
        in store: CollectionStore
    ) async -> Set<CollectionType> {
        if await store.hasSyncedUserCollections(subjectType: subjectType, type: nil) {
            return Set(CollectionType.collectorFilterOrder)
        }
        var result: Set<CollectionType> = []
        for status in CollectionType.collectorFilterOrder {
            let key = OtherCollectionsPartitionKey(subjectType: subjectType, status: status)
            if confirmedOwnPartitions.contains(key) {
                result.insert(status)
            } else if await store.hasSyncedUserCollections(subjectType: subjectType, type: status) {
                result.insert(status)
            }
        }
        return result
    }

    private func warmOwnPartitionsFromLocalCache(for domains: [SubjectType]) async {
        let memoGen = ownMemoGeneration
        let store = container.collectionStore
        for domain in domains {
            guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
            let synced = await syncedStatuses(for: domain, in: store)
            guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
            guard !synced.isEmpty else { continue }
            guard let allCached = try? await store.cachedUserCollections(
                subjectType: domain,
                type: nil
            ) else {
                continue
            }
            guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
            applyCachedDomainToMemo(
                subjectType: domain,
                allItems: allCached,
                syncedStatuses: synced
            )
            let activeKey = OtherCollectionsPartitionKey(subjectType: domain, status: selectedStatus)
            if case .subject(let currentType) = selectedDomain,
               currentType == domain,
               ownCollectionsLoad.valueOrNil == nil,
               confirmedOwnPartitions.contains(activeKey),
               let warmActive = ownPartitionMemo[activeKey] {
                ownCollectionsLoad = .ready(warmActive, fromCache: true)
            }
        }
    }

    private func applyCachedDomainToMemo(
        subjectType: SubjectType,
        allItems: [UserCollectionBo],
        syncedStatuses: Set<CollectionType>
    ) {
        let grouped = Dictionary(grouping: allItems, by: \.type)
        for status in CollectionType.collectorFilterOrder {
            let key = OtherCollectionsPartitionKey(subjectType: subjectType, status: status)
            if syncedStatuses.contains(status) {
                confirmedOwnPartitions.insert(key)
            }
            guard confirmedOwnPartitions.contains(key) else { continue }
            ownPartitionMemo[key] = grouped[status] ?? []
        }
    }

    private func reloadOwnFromLocalCache(subjectType: SubjectType, status: CollectionType) async {
        let gen = ownLoadGeneration
        let memoGen = ownMemoGeneration
        let store = container.collectionStore
        let synced = await syncedStatuses(for: subjectType, in: store)
        guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
        guard let allCached = try? await store.cachedUserCollections(
            subjectType: subjectType,
            type: nil
        ) else {
            return
        }
        guard !Task.isCancelled,
              memoGen == ownMemoGeneration,
              isSelf else {
            return
        }
        applyCachedDomainToMemo(
            subjectType: subjectType,
            allItems: allCached,
            syncedStatuses: synced
        )
        let otherDomains = SubjectType.contentDomains.filter { $0 != subjectType }
        for other in otherDomains {
            guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
            let otherSynced = await syncedStatuses(for: other, in: store)
            guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
            guard !otherSynced.isEmpty else { continue }
            if let otherCached = try? await store.cachedUserCollections(subjectType: other, type: nil) {
                guard !Task.isCancelled, memoGen == ownMemoGeneration, isSelf else { return }
                applyCachedDomainToMemo(
                    subjectType: other,
                    allItems: otherCached,
                    syncedStatuses: otherSynced
                )
            }
        }
        guard !Task.isCancelled,
              gen == ownLoadGeneration,
              isSelf,
              selectedDomain == .subject(subjectType),
              selectedStatus == status else {
            return
        }
        let activeKey = OtherCollectionsPartitionKey(subjectType: subjectType, status: status)
        let previousItems = ownCollectionsLoad.valueOrNil
        if confirmedOwnPartitions.contains(activeKey), let updated = ownPartitionMemo[activeKey] {
            if previousItems != updated {
                ownLocalMutationVersion &+= 1
            }
            ownCollectionsLoad = .ready(updated, fromCache: true)
        } else if let previousItems {
            let fallback = allCached.filter { $0.type == status }
            if previousItems != fallback {
                ownLocalMutationVersion &+= 1
            }
            ownCollectionsLoad = .ready(fallback, fromCache: true)
        }
    }

    /// 订阅当前账号角色/人物收藏确认变更，从详情取消或新增收藏后立即同步本人网格。
    private func observeMonoCollectionChanges() {
        monoChangesTask?.cancel()
        let repo = container.monoRepository
        monoChangesTask = Task { [weak self] in
            let stream = repo.observeCollectionChanges()
            for await change in stream {
                guard let self, !Task.isCancelled else { break }
                guard self.isSelf, change.userId == self.container.accountSession?.userId else {
                    continue
                }
                switch change.type {
                case .character:
                    if !change.isCollected {
                        self.ownLocalMutationVersion &+= 1
                        self.charactersPager?.edit { $0.filter { $0.id != change.id } }
                    }
                    if self.shownMonoDomains.contains(.character) {
                        self.ensureCharactersPager().reload(showIndicator: false)
                    }
                case .person:
                    if !change.isCollected {
                        self.ownLocalMutationVersion &+= 1
                        self.personsPager?.edit { $0.filter { $0.id != change.id } }
                    }
                    if self.shownMonoDomains.contains(.person) {
                        self.ensurePersonsPager().reload(showIndicator: false)
                    }
                }
                self.loadOwnerCounts(refresh: true)
            }
        }
    }

    private func showActiveDomain(forceRefresh: Bool) {
        switch selectedDomain {
        case .subject(let subjectType):
            if isSelf {
                loadOwnPartition(subjectType: subjectType, status: selectedStatus, refresh: forceRefresh)
            } else {
                let key = OtherShelfKey(
                    username: effectiveUsername,
                    subjectType: subjectType,
                    status: selectedStatus
                )
                activeOtherKey = key
                let pager = ensureOtherCollectionsPager()
                if forceRefresh {
                    pager.refresh()
                } else {
                    pager.show(key)
                }
            }
        case .character:
            guard shownMonoDomains.insert(.character).inserted || forceRefresh else { return }
            let pager = ensureCharactersPager()
            if forceRefresh {
                pager.refresh()
            } else {
                pager.show(effectiveUsername)
            }
        case .person:
            guard shownMonoDomains.insert(.person).inserted || forceRefresh else { return }
            let pager = ensurePersonsPager()
            if forceRefresh {
                pager.refresh()
            } else {
                pager.show(effectiveUsername)
            }
        }
    }

    private func loadOwnPartition(
        subjectType: SubjectType,
        status: CollectionType,
        refresh: Bool
    ) {
        ownTask?.cancel()
        let key = OtherCollectionsPartitionKey(subjectType: subjectType, status: status)
        let hasMemoHit: Bool
        if !refresh, confirmedOwnPartitions.contains(key), let cached = ownPartitionMemo[key] {
            ownCollectionsLoad = .ready(cached, fromCache: true)
            hasMemoHit = true
        } else {
            if !refresh {
                ownCollectionsLoad = .pending
            }
            hasMemoHit = false
        }
        ownTask = Task { [weak self] in
            await self?.performOwnReload(
                subjectType: subjectType,
                status: status,
                refresh: refresh,
                keepExisting: refresh || hasMemoHit
            )
        }
    }

    private func performOwnReload(
        subjectType: SubjectType,
        status: CollectionType,
        refresh: Bool,
        keepExisting: Bool
    ) async {
        ownLoadGeneration &+= 1
        let gen = ownLoadGeneration
        let memoGen = ownMemoGeneration
        let partitionKey = OtherCollectionsPartitionKey(subjectType: subjectType, status: status)
        isLoadingOwnPartition = true
        defer {
            if gen == ownLoadGeneration {
                isLoadingOwnPartition = false
            }
        }
        if !keepExisting || ownCollectionsLoad.valueOrNil == nil {
            ownCollectionsLoad = .pending
        }
        let stream = container.collectionStore.getUserCollections(
            subjectType: subjectType,
            type: status,
            refresh: refresh
        )
        for await next in stream {
            guard !Task.isCancelled, gen == ownLoadGeneration else { break }
            if case .ready(let items, let fromCache) = next, memoGen == ownMemoGeneration, isSelf {
                if !fromCache {
                    confirmedOwnPartitions.insert(partitionKey)
                } else if !confirmedOwnPartitions.contains(partitionKey),
                          await container.collectionStore.hasSyncedUserCollections(
                              subjectType: subjectType,
                              type: status
                          ) {
                    guard !Task.isCancelled, gen == ownLoadGeneration else { break }
                    if memoGen == ownMemoGeneration, isSelf {
                        confirmedOwnPartitions.insert(partitionKey)
                    }
                }
                if memoGen == ownMemoGeneration, isSelf, confirmedOwnPartitions.contains(partitionKey) {
                    ownPartitionMemo[partitionKey] = items
                }
            }
            if let hidden = ownCollectionsLoad.hiddenFailure(of: next), hidden != .sessionChanged {
                container.failureNotices.post(failure: hidden)
            }
            ownCollectionsLoad = ownCollectionsLoad.advance(to: next)
        }
        if !Task.isCancelled, memoGen == ownMemoGeneration, isSelf {
            await warmOwnPartitionsFromLocalCache(for: [subjectType])
        }
    }

    private func ensureOtherCollectionsPager() -> Pager<UserCollectionBo, UserCollectionBo> {
        if let existing = otherCollectionsPager {
            return existing
        }
        let store = container.collectionStore
        let pager = Pager<UserCollectionBo, UserCollectionBo>(
            rememberedCapacity: 30,
            read: { [weak self] in
                self?.otherCollections ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.otherCollections
                mutate(&copy)
                self.otherCollections = copy
            },
            idOf: { $0.subjectId },
            fetchPage: { [weak self] offset in
                let target = await MainActor.run { () -> OtherShelfKey? in
                    guard let self else { return nil }
                    if let key = self.activeOtherKey {
                        return key
                    }
                    guard case .subject(let subjectType) = self.selectedDomain else { return nil }
                    return OtherShelfKey(
                        username: self.effectiveUsername,
                        subjectType: subjectType,
                        status: self.selectedStatus
                    )
                }
                guard let target else {
                    return .success(PagedResult(items: [], total: 0, nextOffset: nil))
                }
                return try await store.getUserCollectionsPage(
                    username: target.username,
                    subjectType: target.subjectType,
                    type: target.status,
                    offset: offset
                )
            }
        )
        otherCollectionsPager = pager
        return pager
    }

    private func ensureCharactersPager() -> Pager<RelatedCharacterBo, RelatedCharacterBo> {
        if let existing = charactersPager {
            return existing
        }
        let repo = container.userRepository
        let fallbackKey = userKey
        let pager = Pager<RelatedCharacterBo, RelatedCharacterBo>(
            read: { [weak self] in
                self?.characters ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.characters
                mutate(&copy)
                self.characters = copy
            },
            idOf: { $0.id },
            fetchPage: { [weak self] offset in
                let username = await MainActor.run { self?.effectiveUsername ?? fallbackKey }
                return try await repo.getCharacterCollectionsPage(username: username, offset: offset)
            }
        )
        charactersPager = pager
        return pager
    }

    private func ensurePersonsPager() -> Pager<RelatedPersonBo, RelatedPersonBo> {
        if let existing = personsPager {
            return existing
        }
        let repo = container.userRepository
        let fallbackKey = userKey
        let pager = Pager<RelatedPersonBo, RelatedPersonBo>(
            read: { [weak self] in
                self?.persons ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.persons
                mutate(&copy)
                self.persons = copy
            },
            idOf: { $0.id },
            fetchPage: { [weak self] offset in
                let username = await MainActor.run { self?.effectiveUsername ?? fallbackKey }
                return try await repo.getPersonCollectionsPage(username: username, offset: offset)
            }
        )
        personsPager = pager
        return pager
    }

    private func reportReloadFailure(_ failure: Failure) {
        if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }
}

private enum UserCollectionsControlMetrics {
    static let statusUnderlineHeight: CGFloat = 2
}

private nonisolated struct PartitionStageKey: Hashable, Sendable {
    let domain: ProfileShelfDomain
    let status: CollectionType?
}

struct UserCollectionsScreen: View {
    let userKey: String
    let displayName: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @State private var model: UserCollectionsViewModel
    @State private var editingTarget: CollectionEditTarget?
    @AppStorage(UserCollectionsViewMode.storageKey) private var persistedViewModeRaw: String = UserCollectionsViewMode.grid.rawValue
    @Namespace private var statusUnderlineNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        userKey: String,
        displayName: String,
        initialDomain: ProfileShelfDomain = .subject(.anime),
        container: AppContainer,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.displayName = displayName
        self.container = container
        self.navigation = navigation
        self._model = State(
            initialValue: UserCollectionsViewModel(
                userKey: userKey,
                initialDomain: initialDomain,
                container: container
            )
        )
    }

    private var navigationTitleText: String {
        if model.isSelf {
            return "我的收藏"
        }
        return displayName.isEmpty ? "收藏" : "\(displayName) 的收藏"
    }

    private var effectiveStatus: CollectionType? {
        if case .subject = model.selectedDomain {
            return model.selectedStatus
        }
        return nil
    }

    private var collectionsViewMode: UserCollectionsViewMode {
        UserCollectionsViewMode(rawValue: persistedViewModeRaw) ?? .grid
    }

    private var showListCommentsBinding: Binding<Bool> {
        Binding(
            get: { model.showListComments },
            set: { nextValue in
                guard nextValue != model.showListComments else { return }
                container.selectShowListComments(nextValue)
            }
        )
    }

    var body: some View {
        let stageKey = PartitionStageKey(domain: model.selectedDomain, status: effectiveStatus)

        VStack(alignment: .leading, spacing: 0) {
            inlineControlRow
            ZStack {
                domainContent
                    .id(stageKey)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                value: stageKey
            )
        }
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: navigationTitleText))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.selectedDomain.isMono {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    viewModeToolbarButton
                    optionsToolbarMenu
                }
            }
        }
        .collectionEditSheet(target: $editingTarget, container: container)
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

    private var viewModeToolbarButton: some View {
        let mode = collectionsViewMode
        return Button {
            persistedViewModeRaw = mode.toggled.rawValue
        } label: {
            SwiftUI.Label {
                Text(verbatim: mode.toggleAccessibilityLabel)
            } icon: {
                Image(systemName: mode.toggleSymbolName)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .labelStyle(.iconOnly)
        }
    }

    private var optionsToolbarMenu: some View {
        Menu {
            Section {
                Toggle(isOn: showListCommentsBinding) {
                    SwiftUI.Label {
                        Text(verbatim: "列表显示短评")
                    } icon: {
                        Image(systemName: "text.quote")
                    }
                }
            } header: {
                Text(verbatim: "显示选项")
            }
        } label: {
            SwiftUI.Label {
                Text(verbatim: "显示选项")
            } icon: {
                Image(systemName: "ellipsis")
            }
            .labelStyle(.iconOnly)
        }
    }

    // MARK: - 顶部单行控制条（左侧单枚域 Menu + 右侧无框五态文字切签，彻底告别 M3 FAB 与胶囊汤）

    private var inlineControlRow: some View {
        let domainCrossfade = ChogumiMotion.resolved(
            ChogumiMotion.stageCrossfade,
            reducedMotion: reduceMotion
        )

        return HStack(spacing: ChogumiSpacing.sm) {
            Menu {
                ForEach(SubjectType.contentDomains, id: \.self) { type in
                    domainMenuButton(.subject(type))
                }
                Divider()
                domainMenuButton(.character)
                domainMenuButton(.person)
            } label: {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: model.selectedDomain.systemImage)
                        .font(ChogumiTypography.badge.weight(.semibold))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    Text(verbatim: model.selectedDomain.label)
                        .font(ChogumiTypography.actionSecondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(.caption2, design: .default, weight: .semibold))
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                .foregroundStyle(ChogumiColors.inkPrimary)
                .padding(.horizontal, ChogumiSpacing.sm)
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                .background(ChogumiColors.elevated, in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                }
                .animation(domainCrossfade, value: model.selectedDomain)
            }
            .fixedSize(horizontal: true, vertical: false)

            ZStack(alignment: .center) {
                if case .subject(let subjectType) = model.selectedDomain {
                    ScrollView(.horizontal) {
                        HStack(spacing: ChogumiSpacing.sm) {
                            ForEach(CollectionType.collectorFilterOrder, id: \.self) { status in
                                let isSelected = model.selectedStatus == status
                                let count = model.statusCount(for: status)
                                let label = status.displayLabel(for: subjectType)
                                Button {
                                    model.selectStatus(status)
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                                        Text(verbatim: label)
                                            .font(ChogumiTypography.body.weight(.semibold))
                                            .lineLimit(1)
                                            .hidden()
                                            .overlay {
                                                Text(verbatim: label)
                                                    .font(isSelected ? ChogumiTypography.body.weight(.semibold) : ChogumiTypography.body)
                                                    .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary)
                                                    .lineLimit(1)
                                            }
                                        if count > 0 {
                                            Text(verbatim: String(count))
                                                .font(ChogumiTypography.numericBadge)
                                                .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                                                .lineLimit(1)
                                                .contentTransition(reduceMotion ? .identity : .numericText())
                                        }
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.vertical, ChogumiSpacing.xs)
                                    .overlay(alignment: .bottom) {
                                        if isSelected {
                                            statusActiveUnderline
                                        }
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(.trailing, ChogumiSpacing.xs)
                        .animation(
                            ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
                            value: model.selectedStatus
                        )
                        .animation(
                            reduceMotion ? nil : ChogumiMotion.tapPlace,
                            value: model.ownLocalMutationVersion
                        )
                    }
                    .scrollIndicators(.hidden)
                    .scrollEdgeEffectHidden(true, for: .all)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                } else {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        let monoTotal = model.selectedDomain == .character
                            ? max(model.characters.total, model.characters.items.count)
                            : max(model.persons.total, model.persons.items.count)
                        if monoTotal > 0 {
                            Text(verbatim: "共 \(String(monoTotal)) 位")
                                .font(ChogumiTypography.meta.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .contentTransition(reduceMotion ? .identity : .numericText())
                        }
                    }
                    .id(model.selectedDomain)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .animation(domainCrossfade, value: model.selectedDomain)
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.sm)
    }

    @ViewBuilder
    private var statusActiveUnderline: some View {
        if reduceMotion {
            Capsule()
                .fill(ChogumiColors.accent)
                .frame(height: UserCollectionsControlMetrics.statusUnderlineHeight)
                .accessibilityHidden(true)
        } else {
            Capsule()
                .fill(ChogumiColors.accent)
                .frame(height: UserCollectionsControlMetrics.statusUnderlineHeight)
                .matchedGeometryEffect(
                    id: "user-collections-status-underline",
                    in: statusUnderlineNamespace
                )
                .accessibilityHidden(true)
        }
    }

    private func domainMenuButton(_ domain: ProfileShelfDomain) -> some View {
        let count = domain.count(in: model.ownerUser)
        let title = count > 0 ? "\(domain.label)  \(String(count))" : domain.label
        return Button {
            model.selectDomain(domain)
        } label: {
            SwiftUI.Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: model.selectedDomain == domain ? "checkmark" : domain.systemImage)
            }
        }
    }

    // MARK: - 域内容主体

    @ViewBuilder
    private var domainContent: some View {
        switch model.selectedDomain {
        case .subject(let subjectType):
            if model.isSelf {
                ownSubjectGrid(subjectType: subjectType)
            } else {
                otherSubjectGrid(subjectType: subjectType)
            }
        case .character, .person:
            ProfileMonoCollectionsGrid(
                model: model, navigation: navigation, surface: "userCollections", topSpacing: ChogumiSpacing.xs
            )
        }
    }

    private func ownSubjectGrid(subjectType: SubjectType) -> some View {
        ZStack {
            switch model.ownCollectionsLoad {
            case .pending:
                ScrollView(.vertical) {
                    subjectSkeletonStage
                        .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            case .failed(let failure):
                PageStateScrollStage(
                    canvasColor: nil,
                    onRefresh: { await model.refreshActive() }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retryActive() }
                    )
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            case .ready(let items, _):
                if items.isEmpty {
                    PageStateScrollStage(
                        canvasColor: nil,
                        onRefresh: { await model.refreshActive() }
                    ) {
                        EmptyWireframeView(
                            style: collectionsViewMode.wireframeStyle,
                            title: "暂无\(model.selectedStatus.displayLabel(for: subjectType))的\(subjectType.displayName)",
                            message: "标记对应状态后作品会同步显示在这里。"
                        )
                    }
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                } else {
                    ScrollView(.vertical) {
                        subjectCollectionStage(
                            subjectType: subjectType,
                            items: items,
                            showsViewerOrb: false
                        )
                        .padding(.bottom, ChogumiSpacing.xxl)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .refreshable {
                        await model.refreshActive()
                    }
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
            }
        }
        .animation(
            reduceMotion ? nil : ChogumiMotion.tapPlace,
            value: model.ownLocalMutationVersion
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: model.ownCollectionsLoad.valueOrNil?.isEmpty
        )
    }

    @ViewBuilder
    private func otherSubjectGrid(subjectType: SubjectType) -> some View {
        let list = model.otherCollections
        if list.isLoading && list.items.isEmpty {
            ScrollView(.vertical) {
                subjectSkeletonStage
                    .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        } else if let failure = list.error, list.items.isEmpty {
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: { await model.refreshActive() }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.retryActive() }
                )
            }
        } else if list.isConfirmedEmpty {
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: { await model.refreshActive() }
            ) {
                EmptyWireframeView(
                    style: collectionsViewMode.wireframeStyle,
                    title: "暂无\(model.selectedStatus.displayLabel(for: subjectType))的\(subjectType.displayName)",
                    message: "对方在该状态下还没有公开收藏。"
                )
            }
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    subjectCollectionStage(
                        subjectType: subjectType,
                        items: list.items,
                        showsViewerOrb: true
                    )
                    let status = model.selectedStatus
                    ChogumiPaginationFooter(list: list) {
                        model.loadMore(for: .subject(subjectType), expectedStatus: status)
                    }
                }
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .refreshable {
                await model.refreshActive()
            }
        }
    }

    private func subjectCollectionStage(
        subjectType: SubjectType,
        items: [UserCollectionBo],
        showsViewerOrb: Bool
    ) -> some View {
        ZStack(alignment: .top) {
            Group {
                switch collectionsViewMode {
                case .grid:
                    subjectPosterGrid(
                        subjectType: subjectType,
                        items: items,
                        showsViewerOrb: showsViewerOrb
                    )
                case .list:
                    subjectEditorialList(
                        subjectType: subjectType,
                        items: items,
                        showsViewerOrb: showsViewerOrb
                    )
                }
            }
            .id(collectionsViewMode)
            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: collectionsViewMode
        )
    }

    private func subjectPosterGrid(
        subjectType: SubjectType,
        items: [UserCollectionBo],
        showsViewerOrb: Bool
    ) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
            count: ProfileLayoutMetrics.shelfGridColumnCount
        )
        return LazyVGrid(columns: columns, spacing: ChogumiSpacing.md) {
            ForEach(items, id: \.subjectId) { item in
                subjectPosterCell(
                    subjectType: subjectType,
                    item: item,
                    showsViewerOrb: showsViewerOrb
                )
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.top, ChogumiSpacing.xxs)
    }

    private func subjectEditorialList(
        subjectType: SubjectType,
        items: [UserCollectionBo],
        showsViewerOrb: Bool
    ) -> some View {
        let firstSubjectId = items.first?.subjectId
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items, id: \.subjectId) { item in
                subjectEditorialListRow(
                    subjectType: subjectType,
                    item: item,
                    showsViewerOrb: showsViewerOrb,
                    showsTopDivider: item.subjectId != firstSubjectId
                )
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: model.showListComments
        )
    }

    private func subjectEditorialListRow(
        subjectType: SubjectType,
        item: UserCollectionBo,
        showsViewerOrb: Bool,
        showsTopDivider: Bool
    ) -> some View {
        let subject = item.subject ?? SubjectBo(
            id: item.subjectId,
            type: item.subjectType,
            name: "#\(String(item.subjectId))",
            nameCn: ""
        )
        let nowMillis = container.appTime.nowMillis
        let row = UserCollectionListRowPresentation.project(item, nowMillis: nowMillis)
        let displayedComment = UserCollectionListRowPresentation.displayedComment(
            from: row,
            showListComments: model.showListComments
        )
        let isExpanded = model.expandedCommentSubjectIds.contains(item.subjectId)
        let viewerType = showsViewerOrb ? model.viewerCollectionType(for: item.subjectId) : nil
        let isPendingMark = model.hasPendingMark(for: item.subjectId)
        let effectiveCurrent = showsViewerOrb ? viewerType : item.type
        let commentPreview = SubjectCollectionCommentPreview.make(
            for: item,
            coverQuality: model.coverQuality,
            nowMillis: nowMillis
        )
        let openSubject: @MainActor () -> Void = {
            SubjectCoverHintCache.shared.record(
                subjectId: item.subjectId,
                coverURL: subject.coverURL,
                displayName: subject.displayName
            )
            navigation.openSubject(id: item.subjectId)
        }

        var accessibilityParts = [row.title]
        if let viewerType {
            let statusLabel = viewerType.displayLabel(for: item.subjectType)
            accessibilityParts.append(isPendingMark ? "\(statusLabel)，待提交" : statusLabel)
        }
        if let ratingText = row.ratingText {
            accessibilityParts.append(ratingText)
        }
        if let dateText = row.dateText {
            accessibilityParts.append(dateText)
        }
        let posterAccessibilityLabel = accessibilityParts.joined(separator: "，")

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                Button(action: openSubject) {
                    SubjectPoster(
                        rawURL: subject.coverURL,
                        quality: model.coverQuality,
                        cornerRadius: ProfileLayoutMetrics.collectionListPosterCornerRadius
                    ) {
                        if let viewerType {
                            ChogumiCoverBadgeOverlay(
                                posterCornerRadius: ProfileLayoutMetrics.collectionListPosterCornerRadius,
                                topTrailing: {
                                    ChogumiCoverCollectionOrb(
                                        collectionType: viewerType,
                                        subjectType: item.subjectType,
                                        isPending: isPendingMark
                                    )
                                }
                            )
                        }
                    }
                    .frame(
                        width: ProfileLayoutMetrics.collectionListPosterSize.width,
                        height: ProfileLayoutMetrics.collectionListPosterSize.height
                    )
                    .chogumiCardZoomPosterAnchor(cornerRadius: ProfileLayoutMetrics.collectionListPosterCornerRadius)
                    .contentShape(ChogumiCornerShape(radius: ProfileLayoutMetrics.collectionListPosterCornerRadius))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: posterAccessibilityLabel))
                .subjectCollectionContextMenu(
                    subjectId: item.subjectId,
                    subjectType: item.subjectType,
                    currentCollectionType: effectiveCurrent,
                    hasPendingMark: isPendingMark,
                    origin: model.markOrigin,
                    cornerRadius: ProfileLayoutMetrics.collectionListPosterCornerRadius,
                    commentPreview: commentPreview,
                    container: container,
                    onOpenDetail: openSubject,
                    onEditCollection: {
                        editingTarget = CollectionEditTarget(id: subject.id, fallbackSubject: subject)
                    }
                )

                Button(action: openSubject) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: row.title)
                            .font(ChogumiTypography.body.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if let originalTitle = row.originalTitle {
                            Text(verbatim: originalTitle)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Spacer(minLength: ChogumiSpacing.xxs)

                        if row.ratingText != nil || row.dateText != nil || row.tagsText != nil {
                            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                                if let ratingText = row.ratingText {
                                    Text(verbatim: ratingText)
                                        .font(ChogumiTypography.numericBadge)
                                        .foregroundStyle(ChogumiColors.warning)
                                        .lineLimit(1)
                                        .fixedSize()
                                }

                                if let dateText = row.dateText {
                                    Text(verbatim: dateText)
                                        .font(ChogumiTypography.badge.monospacedDigit())
                                        .foregroundStyle(ChogumiColors.inkTertiary)
                                        .lineLimit(1)
                                        .fixedSize()
                                }

                                if let tagsText = row.tagsText {
                                    Text(verbatim: tagsText)
                                        .font(ChogumiTypography.badge)
                                        .foregroundStyle(ChogumiColors.inkTertiary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: ProfileLayoutMetrics.collectionListPosterSize.height,
                        alignment: .topLeading
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }

            if let displayedComment {
                UserCollectionListCommentBlock(
                    text: displayedComment,
                    isExpanded: isExpanded,
                    onOpenSubject: openSubject,
                    onToggleExpanded: {
                        model.toggleCommentExpanded(subjectId: item.subjectId)
                    },
                    onResetExpanded: {
                        model.collapseComment(subjectId: item.subjectId)
                    }
                )
            }
        }
        .padding(.vertical, ChogumiSpacing.sm)
        .overlay(alignment: .top) {
            if showsTopDivider {
                ChogumiFeatheredDivider(leadingInset: 0, trailingInset: 0)
            }
        }
        .chogumiCardZoomTouchScope(
            target: .subject(id: item.subjectId),
            surface: showsViewerOrb
                ? "userCollections.other.list.\(subjectType.rawValue)"
                : "userCollections.own.list.\(subjectType.rawValue)"
        )
    }

    private func subjectPosterCell(
        subjectType: SubjectType,
        item: UserCollectionBo,
        showsViewerOrb: Bool
    ) -> some View {
        let subject = item.subject ?? SubjectBo(
            id: item.subjectId,
            type: item.subjectType,
            name: "#\(String(item.subjectId))",
            nameCn: ""
        )
        let viewerType = showsViewerOrb ? model.viewerCollectionType(for: item.subjectId) : nil
        let isPendingMark = model.hasPendingMark(for: item.subjectId)
        let effectiveCurrent = showsViewerOrb ? viewerType : item.type
        let commentPreview = SubjectCollectionCommentPreview.make(
            for: item,
            coverQuality: model.coverQuality,
            nowMillis: container.appTime.nowMillis
        )
        let openSubject: @MainActor () -> Void = {
            SubjectCoverHintCache.shared.record(
                subjectId: item.subjectId,
                coverURL: subject.coverURL,
                displayName: subject.displayName
            )
            navigation.openSubject(id: item.subjectId)
        }

        var accessibilityParts = [subject.displayName]
        if let viewerType {
            let statusLabel = viewerType.displayLabel(for: item.subjectType)
            accessibilityParts.append(isPendingMark ? "\(statusLabel)，待提交" : statusLabel)
        }
        if item.rate > 0 {
            accessibilityParts.append("★ \(String(item.rate))")
        }
        if let resolvedScore = ChogumiCoverScoreBadge.resolvedBadge(
            score: subject.ratingScore,
            rank: subject.ratingRank,
            features: model.features
        ) {
            switch resolvedScore {
            case .score(let value):
                accessibilityParts.append("评分 \(value)")
            case .rank(let value):
                accessibilityParts.append("排名 \(value)")
            }
        }
        let posterAccessibilityLabel = accessibilityParts.joined(separator: "，")

        return VStack(alignment: .leading, spacing: 0) {
            Button(action: openSubject) {
                SubjectPoster(
                    rawURL: subject.coverURL,
                    quality: model.coverQuality,
                    cornerRadius: ChogumiRadius.md,
                    aspectRatio: ProfileLayoutMetrics.coverAspectRatio
                ) {
                    ChogumiCoverBadgeOverlay(
                        posterCornerRadius: ChogumiRadius.md,
                        topTrailing: {
                            if let viewerType {
                                ChogumiCoverCollectionOrb(
                                    collectionType: viewerType,
                                    subjectType: item.subjectType,
                                    isPending: isPendingMark
                                )
                            }
                        },
                        bottomLeading: {
                            if item.rate > 0 {
                                ChogumiCoverTagBadge(
                                    text: "★ \(String(item.rate))",
                                    cornerRadius: ChogumiRadius.md
                                )
                            }
                        },
                        bottomTrailing: {
                            ChogumiCoverScoreBadge(
                                score: subject.ratingScore,
                                rank: subject.ratingRank,
                                features: model.features,
                                cornerRadius: ChogumiRadius.md
                            )
                        }
                    )
                }
                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)
                .contentShape(ChogumiCornerShape(radius: ChogumiRadius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: posterAccessibilityLabel))
            .subjectCollectionContextMenu(
                subjectId: item.subjectId,
                subjectType: item.subjectType,
                currentCollectionType: effectiveCurrent,
                hasPendingMark: isPendingMark,
                origin: model.markOrigin,
                cornerRadius: ChogumiRadius.md,
                commentPreview: commentPreview,
                container: container,
                onOpenDetail: openSubject,
                onEditCollection: {
                    editingTarget = CollectionEditTarget(id: subject.id, fallbackSubject: subject)
                }
            )

            Button(action: openSubject) {
                Text(verbatim: subject.displayName)
                    .font(ChogumiTypography.meta.weight(.medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, ChogumiSpacing.xs)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .chogumiCardZoomTouchScope(
            target: .subject(id: item.subjectId),
            surface: showsViewerOrb
                ? "userCollections.other.\(subjectType.rawValue)"
                : "userCollections.own.\(subjectType.rawValue)"
        )
    }

    @ViewBuilder
    private var subjectSkeletonStage: some View {
        switch collectionsViewMode {
        case .grid:
            subjectSkeletonGrid
        case .list:
            subjectSkeletonList
        }
    }

    private var subjectSkeletonList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(0..<6, id: \.self) { index in
                HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                    ChogumiCornerShape(radius: ProfileLayoutMetrics.collectionListPosterCornerRadius)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: ProfileLayoutMetrics.collectionListPosterSize.width,
                            height: ProfileLayoutMetrics.collectionListPosterSize.height
                        )

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: 168, height: ChogumiSpacing.sm)
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.75))
                            .frame(width: 112, height: ChogumiSpacing.xs)
                        Spacer(minLength: ChogumiSpacing.xs)
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.65))
                            .frame(width: 140, height: ChogumiSpacing.xs)
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: ProfileLayoutMetrics.collectionListPosterSize.height,
                        alignment: .topLeading
                    )
                }
                .padding(.vertical, ChogumiSpacing.sm)
                .overlay(alignment: .top) {
                    if index > 0 {
                        ChogumiFeatheredDivider(leadingInset: 0, trailingInset: 0)
                    }
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .accessibilityHidden(true)
    }

    private var subjectSkeletonGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
            count: ProfileLayoutMetrics.shelfGridColumnCount
        )
        return LazyVGrid(columns: columns, spacing: ChogumiSpacing.md) {
            ForEach(0..<9, id: \.self) { _ in
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    ChogumiCornerShape(radius: ChogumiRadius.md)
                        .fill(ChogumiColors.skeletonFill)
                        .aspectRatio(ProfileLayoutMetrics.coverAspectRatio, contentMode: .fit)
                    Capsule()
                        .fill(ChogumiColors.skeletonFill.opacity(0.75))
                        .frame(height: 12)
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.top, ChogumiSpacing.xs)
        .accessibilityHidden(true)
    }

}

private struct UserCollectionListCommentBlock: View {
    let text: String
    let isExpanded: Bool
    let onOpenSubject: () -> Void
    let onToggleExpanded: () -> Void
    let onResetExpanded: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var collapsedMeasurement: UserCollectionCommentMeasurement?
    @State private var fullMeasurement: UserCollectionCommentMeasurement?

    private var showsToggleButton: Bool {
        UserCollectionListRowPresentation.showsCommentFoldToggle(
            text: text,
            isExpanded: isExpanded,
            dynamicTypeSize: dynamicTypeSize,
            collapsed: collapsedMeasurement,
            full: fullMeasurement
        )
    }

    var body: some View {
        let lineSpacing = ChogumiReadingMetrics.lineSpacing(for: .standard, role: .compact)
        let currentText = text
        let currentExpanded = isExpanded
        let currentDynamicType = dynamicTypeSize

        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            Button(action: onOpenSubject) {
                Text(verbatim: text)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineSpacing(lineSpacing)
                    .lineLimit(isExpanded ? nil : ProfileLayoutMetrics.collectionListCommentFoldLineLimit)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: UserCollectionCommentMeasurement.self) { proxy in
                        UserCollectionCommentMeasurement(
                            text: currentText,
                            isExpanded: currentExpanded,
                            dynamicTypeSize: currentDynamicType,
                            width: proxy.size.width,
                            height: proxy.size.height
                        )
                    } action: { _, measurement in
                        if !measurement.isExpanded, measurement.width > 0, measurement.height > 0 {
                            collapsedMeasurement = measurement
                        }
                    }
                    .background(alignment: .topLeading) {
                        if !isExpanded {
                            Text(verbatim: text)
                                .font(ChogumiTypography.body)
                                .lineSpacing(lineSpacing)
                                .lineLimit(nil)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .hidden()
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                                .onGeometryChange(for: UserCollectionCommentMeasurement.self) { proxy in
                                    UserCollectionCommentMeasurement(
                                        text: currentText,
                                        isExpanded: false,
                                        dynamicTypeSize: currentDynamicType,
                                        width: proxy.size.width,
                                        height: proxy.size.height
                                    )
                                } action: { _, measurement in
                                    if measurement.width > 0, measurement.height > 0 {
                                        fullMeasurement = measurement
                                    }
                                }
                        }
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if showsToggleButton {
                Button {
                    ChogumiPushZoomRegistry.shared.clearTouchDown()
                    withAnimation(
                        ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
                    ) {
                        onToggleExpanded()
                    }
                } label: {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: isExpanded ? "收起" : "展开")
                            .font(ChogumiTypography.badge.weight(.medium))
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(.caption2, design: .default, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ChogumiColors.accent)
                    .padding(.vertical, ChogumiSpacing.xxs)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, ChogumiSpacing.xs)
        .onChange(of: text) { _, _ in
            if isExpanded {
                onResetExpanded()
            }
        }
    }
}
