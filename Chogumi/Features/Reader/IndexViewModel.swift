import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 目录编辑 / 评语 / 收录链接半屏状态

struct IndexEditorDraft: Identifiable, Equatable, Sendable {
    let id = UUID()
    var title: String
    var description: String
    var isPrivate: Bool
    var isSaving = false
}

struct IndexEntryCommentDraft: Identifiable, Equatable, Sendable {
    var id: Int { entryId }
    let entryId: Int
    let entryTitle: String
    let order: Int
    let original: String
    var text: String
    var isSaving = false

    var canSave: Bool {
        !isSaving && text.trimmingCharacters(in: .whitespacesAndNewlines) != original.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct IndexLinkDraft: Identifiable, Equatable, Sendable {
    let id = UUID()
    var text: String
    var comment: String = ""
    var isAdding = false

    var parsedLink: IndexLink? {
        BgmWeb.parseIndexLink(text)
    }
}

// MARK: - 目录详情与管理状态模型（严格复用安卓 IndexDetailsViewModel 成熟边界）

@Observable
@MainActor
final class IndexViewModel {
    let indexId: Int
    let container: AppContainer
    let markOrigin = MarkOrigin()

    // MARK: 核心头部、收藏与删除状态

    private(set) var detailsLoad: Load<IndexDetailsBo> = .pending
    private(set) var isRefreshing = false
    private(set) var isCollected = false
    private(set) var collectCount = 0
    private(set) var isMutatingCollect = false
    private(set) var isDeletingIndex = false
    private(set) var isDeleted = false
    private(set) var remainingEditQuota = indexEditsPerWindow

    // MARK: 二元分页（收录 / 留言）与收录分页状态

    var activePane: IndexPane = .entries
    private(set) var selectedCategory: IndexCategory = .subject
    private(set) var entrySort: IndexEntrySort = .order
    private(set) var entriesList = PagedList<IndexEntryBo>(isLoading: true)
    private(set) var isReordering = false
    var isReorderMode = false

    // MARK: 留言状态（无贴贴，复用 FloorReading + 折叠式回复坞）

    private(set) var commentsLoad: Load<[CommentThreadBo]> = .pending
    private(set) var blockedUsers: BlockedUsers?
    private(set) var collectionMarks = CollectionMarks()
    var commentSort: TopicSort = .floor
    var commentCreatorOnly = false
    var composerState = ReaderReplyComposerState()
    var quoteJumpState = QuoteJumpReturnState()
    var isTurnstilePresented = false

    private struct PendingIndexReplySubmit {
        let submittedRawText: String
        let submittedTarget: ReaderReplyTarget?
        let finalContent: String
        let replyTo: Int
        let draftKey: String
        let sessionGen: UInt64
        let expectedSession: AccountSession
    }

    // MARK: 管理弹窗与收藏编辑状态

    var editorDraft: IndexEditorDraft?
    var entryCommentDraft: IndexEntryCommentDraft?
    var linkDraft: IndexLinkDraft?
    var activeCollectionEditTarget: CollectionEditTarget?

    // MARK: 内部任务、分页器与串行写锁

    @ObservationIgnored private let draftHelper: CommentReplyDraftHelper
    @ObservationIgnored private var entriesPager: Pager<IndexEntryBo, IndexEntryBo>?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var pageLoadTask: Task<Void, Never>?
    @ObservationIgnored private var loadAllTask: Task<Void, Never>?
    @ObservationIgnored private var commentsTask: Task<Void, Never>?
    @ObservationIgnored private var collectTask: Task<Void, Never>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var marksTask: Task<Void, Never>?
    @ObservationIgnored private var draftRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var entryWriteTailTask: Task<Void, Never>?

    @ObservationIgnored private var pageGeneration: UInt64 = 0
    @ObservationIgnored private var entriesGeneration: UInt64 = 0
    @ObservationIgnored private var commentsGeneration: UInt64 = 0
    @ObservationIgnored private var collectMutationGeneration: UInt64 = 0
    @ObservationIgnored private var draftSessionGeneration: UInt64 = 0
    @ObservationIgnored private var composerEditGeneration: UInt64 = 0
    @ObservationIgnored private var editorGeneration: UInt64 = 0
    @ObservationIgnored private var linkGeneration: UInt64 = 0
    @ObservationIgnored private var commentDraftGeneration: UInt64 = 0
    @ObservationIgnored private var draftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var draftPersistenceGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var editingSession: SessionState?
    @ObservationIgnored private var pendingReplySubmit: PendingIndexReplySubmit?

    #if DEBUG
    @ObservationIgnored private let isPreviewFixture: Bool
    @ObservationIgnored private let previewFeaturesOverride: AppFeatures?
    #endif

    init(indexId: Int, container: AppContainer) {
        self.indexId = indexId
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
        #if DEBUG
        self.isPreviewFixture = false
        self.previewFeaturesOverride = nil
        #endif
    }

    #if DEBUG
    init(
        previewIndexId: Int,
        details: IndexDetailsBo,
        entries: [IndexEntryBo],
        comments: [CommentThreadBo] = [],
        collectionMarks: CollectionMarks = CollectionMarks(),
        features: AppFeatures = AppRouter.defaultFeatures,
        container: AppContainer
    ) {
        self.indexId = previewIndexId
        self.container = container
        self.draftHelper = CommentReplyDraftHelper(draftRepository: container.draftRepository)
        self.detailsLoad = .ready(details, fromCache: true)
        self.isCollected = details.isCollected
        self.collectCount = details.collects
        self.selectedCategory = defaultIndexCategory(details)
        self.entriesList = PagedList(
            items: entries,
            total: entries.count,
            nextOffset: nil,
            isLoading: false
        )
        self.commentsLoad = .ready(comments, fromCache: true)
        self.blockedUsers = BlockedUsers.none
        self.collectionMarks = collectionMarks
        self.isPreviewFixture = true
        self.previewFeaturesOverride = features
    }
    #endif

    isolated deinit {
        pageLoadTask?.cancel()
        loadAllTask?.cancel()
        commentsTask?.cancel()
        collectTask?.cancel()
        blocklistTask?.cancel()
        marksTask?.cancel()
        draftRestoreTask?.cancel()
        entryWriteTailTask?.cancel()
    }

    // MARK: - 派生状态

    var features: AppFeatures {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride
        }
        #endif
        return container.resolvedFeatures
    }

    var surface: CommentSurface {
        .index(indexId: indexId)
    }

    var details: IndexDetailsBo? {
        detailsLoad.valueOrNil
    }

    var isOwn: Bool {
        details?.isOwn == true
    }

    var canToggleCollection: Bool {
        IndexDetailsPresentation.showsCollectControl(for: details)
    }

    var webURL: URL? {
        URL(string: BgmWeb.indexURL(id: indexId))
    }

    var hasMoreEntries: Bool {
        entriesList.nextOffset != nil
    }

    var needsAllEntries: Bool {
        indexEntriesNeedAll(sort: entrySort, isOwn: isOwn)
    }

    var isRatingPendingFullLoad: Bool {
        entrySort == .rating && hasMoreEntries
    }

    var displayedEntries: [IndexEntryBo] {
        sortIndexEntries(
            entriesList.items,
            sort: entrySort,
            publicRatings: features.publicRatings
        )
    }

    var activeCategoryTotal: Int {
        if entriesList.total > 0 {
            return entriesList.total
        }
        if let details,
           let matched = details.categoryCounts.first(where: { $0.category == selectedCategory }) {
            return matched.count
        }
        return entriesList.items.count
    }

    var totalEntriesCount: Int {
        guard let details else { return 0 }
        return IndexDetailsPresentation.totalEntriesCount(from: details)
    }

    var totalCommentsCount: Int {
        let serverCount = details?.replies ?? 0
        let loadedCount = commentReading.floors.count
        return max(serverCount, loadedCount)
    }

    var canReorder: Bool {
        IndexDetailsPresentation.canReorderEntries(
            details: details,
            sort: entrySort,
            hasMore: hasMoreEntries,
            isLoading: entriesList.isLoading || entriesList.error != nil || isReordering || entryCommentDraft?.isSaving == true
        )
    }

    var activeReplyDraftKey: String {
        CommentRepository.draftKey(
            box: .index(indexId: indexId),
            postId: composerState.replyTarget?.postId ?? 0
        )
    }

    var commentReading: FloorReading {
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
        let creatorId = details?.creator?.id
        return FloorReading(
            threads: threads,
            allQuoteTargets: resolveQuoteTargets(quotablePosts),
            opCreatorId: (creatorId ?? 0) > 0 ? creatorId : nil,
            firstIsPost: false,
            sort: commentSort,
            opOnly: commentCreatorOnly,
            blocked: blockedUsers
        )
    }

    // MARK: - 生命周期与并发观测

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        ensurePager()
        startObservers()
        triggerInitialLoad()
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
        draftSessionGeneration &+= 1
        composerEditGeneration &+= 1
        editorGeneration &+= 1
        linkGeneration &+= 1
        commentDraftGeneration &+= 1
        collectMutationGeneration &+= 1
        pageLoadTask?.cancel()
        loadAllTask?.cancel()
        commentsTask?.cancel()
        collectTask?.cancel()
        draftRestoreTask?.cancel()
        draftHelper.resetOwner()
        draftPersistenceGate.reset()
        editingSession = container.isAuthenticated ? container.sessionState : nil
        detailsLoad = .pending
        isCollected = false
        collectCount = 0
        isMutatingCollect = false
        commentsLoad = .pending
        entriesList = PagedList(isLoading: true)
        composerState = ReaderReplyComposerState()
        isTurnstilePresented = false
        pendingReplySubmit = nil
        isReorderMode = false
        editorDraft = nil
        entryCommentDraft = nil
        linkDraft = nil
        triggerInitialLoad()
        if container.isAuthenticated {
            scheduleRestoreDraft()
        }
    }

    func triggerInitialLoad() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        pageLoadTask?.cancel()
        pageLoadTask = Task { [weak self] in
            await self?.loadInitialPage()
        }
    }

    func reloadAll() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        pageLoadTask?.cancel()
        let task = Task<Void, Never> { [weak self] in
            await self?.refreshAll()
        }
        pageLoadTask = task
        await task.value
    }

    private func loadInitialPage() async {
        pageGeneration &+= 1
        let gen = pageGeneration
        if detailsLoad.valueOrNil == nil {
            detailsLoad = .pending
        }
        remainingEditQuota = await container.indexRepository.remainingEditQuota()

        do {
            let outcome = try await container.indexRepository.getIndex(id: indexId)
            guard !Task.isCancelled, gen == pageGeneration else { return }
            switch outcome {
            case .success(let fresh):
                selectedCategory = defaultIndexCategory(fresh)
                isCollected = fresh.isCollected
                collectCount = fresh.collects
                detailsLoad = .ready(fresh, fromCache: false)
                triggerCommentsLoad()
                fetchEntries(keepItems: false)
            case .failed(let failure):
                if let existing = detailsLoad.valueOrNil {
                    detailsLoad = .ready(existing, fromCache: true)
                    postFailureNotice(failure)
                } else {
                    detailsLoad = .failed(failure)
                }
            }
        } catch {
            return
        }
    }

    private func refreshAll() async {
        pageGeneration &+= 1
        let gen = pageGeneration
        let collectGenAtStart = collectMutationGeneration
        let hadCollectAtStart = isMutatingCollect
        isRefreshing = true
        defer {
            if gen == pageGeneration {
                isRefreshing = false
            }
        }

        remainingEditQuota = await container.indexRepository.remainingEditQuota()
        do {
            let outcome = try await container.indexRepository.getIndex(id: indexId)
            guard !Task.isCancelled, gen == pageGeneration else { return }
            switch outcome {
            case .success(let fresh):
                let preserveCollect = hadCollectAtStart || isMutatingCollect || collectGenAtStart != collectMutationGeneration
                let nextDetails = IndexDetailsBo(
                    id: fresh.id,
                    title: fresh.title,
                    description: fresh.description,
                    total: fresh.total,
                    collects: preserveCollect ? collectCount : fresh.collects,
                    replies: fresh.replies,
                    typeCounts: fresh.typeCounts,
                    categoryCounts: fresh.categoryCounts,
                    createdAtMillis: fresh.createdAtMillis,
                    updatedAtMillis: fresh.updatedAtMillis,
                    creator: fresh.creator,
                    isCollected: preserveCollect ? isCollected : fresh.isCollected,
                    isPrivate: fresh.isPrivate,
                    isOwn: fresh.isOwn
                )
                if !preserveCollect {
                    isCollected = fresh.isCollected
                    collectCount = fresh.collects
                }
                let reconciled = IndexDetailsPresentation.reconciledCategory(
                    current: selectedCategory,
                    details: nextDetails
                )
                let categoryChanged = reconciled != selectedCategory
                if categoryChanged {
                    selectedCategory = reconciled
                    entrySort = .order
                    isReorderMode = false
                }
                detailsLoad = .ready(nextDetails, fromCache: false)
                triggerCommentsLoad()
                fetchEntries(keepItems: !categoryChanged)
                await entriesPager?.waitForIdle()
            case .failed(let failure):
                postFailureNotice(failure)
            }
        } catch {
            return
        }
    }

    /// 写操作完成后仅刷新头部信息，严格保留当前屏上 `isCollected` 与 `collectCount` 防止覆盖并发收藏切换。
    private func refreshDetailsPreservingCollect() {
        let sessionSnapshot = container.sessionState
        let pageGen = pageGeneration
        Task { [weak self] in
            guard let self else { return }
            let quota = await self.container.indexRepository.remainingEditQuota()
            guard !Task.isCancelled, self.container.sessionState == sessionSnapshot else { return }
            self.remainingEditQuota = quota
            do {
                let outcome = try await self.container.indexRepository.getIndex(id: self.indexId)
                guard !Task.isCancelled,
                      self.container.sessionState == sessionSnapshot,
                      self.pageGeneration == pageGen else { return }
                if case .success(let fresh) = outcome {
                    let merged = IndexDetailsBo(
                        id: fresh.id,
                        title: fresh.title,
                        description: fresh.description,
                        total: fresh.total,
                        collects: self.collectCount,
                        replies: fresh.replies,
                        typeCounts: fresh.typeCounts,
                        categoryCounts: fresh.categoryCounts,
                        createdAtMillis: fresh.createdAtMillis,
                        updatedAtMillis: fresh.updatedAtMillis,
                        creator: fresh.creator,
                        isCollected: self.isCollected,
                        isPrivate: fresh.isPrivate,
                        isOwn: fresh.isOwn
                    )
                    let reconciled = IndexDetailsPresentation.reconciledCategory(
                        current: self.selectedCategory,
                        details: merged
                    )
                    let categoryChanged = reconciled != self.selectedCategory
                    if categoryChanged {
                        self.selectedCategory = reconciled
                        self.entrySort = .order
                        self.isReorderMode = false
                    }
                    self.detailsLoad = .ready(merged, fromCache: false)
                    if categoryChanged {
                        self.fetchEntries(keepItems: false)
                    }
                }
            } catch {
                return
            }
        }
    }

    // MARK: - 类别、排序与分页加载

    func selectCategory(_ category: IndexCategory) {
        guard category != selectedCategory else { return }
        selectedCategory = category
        entrySort = .order
        isReorderMode = false
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        fetchEntries(keepItems: false)
    }

    func selectEntrySort(_ sort: IndexEntrySort) {
        guard sort != entrySort else { return }
        entrySort = sort
        if sort != .order {
            isReorderMode = false
        }
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        if needsAllEntries, hasMoreEntries {
            scheduleLoadAllEntries(retryFailedPage: entriesList.loadMoreError != nil)
        }
    }

    func loadMoreEntries() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        entriesPager?.loadMore()
    }

    func retryEntries() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        fetchEntries(keepItems: false)
    }

    func retryLoadAllEntries() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasMoreEntries else { return }
        scheduleLoadAllEntries(retryFailedPage: true)
    }

    private func fetchEntries(keepItems: Bool) {
        ensurePager()
        entriesGeneration &+= 1
        loadAllTask?.cancel()
        entriesPager?.refresh(keepItems: keepItems)
        if needsAllEntries {
            scheduleLoadAllEntries(retryFailedPage: false)
        }
    }

    private func scheduleLoadAllEntries(retryFailedPage: Bool = false) {
        loadAllTask?.cancel()
        let gen = entriesGeneration
        loadAllTask = Task { [weak self] in
            guard let self else { return }
            if retryFailedPage, self.entriesGeneration == gen, self.hasMoreEntries, self.needsAllEntries {
                await self.entriesPager?.waitForIdle()
                guard !Task.isCancelled,
                      self.entriesGeneration == gen,
                      self.hasMoreEntries,
                      self.entriesList.error == nil,
                      self.needsAllEntries else { return }
                self.entriesPager?.loadMore()
            }
            while !Task.isCancelled, self.entriesGeneration == gen {
                await self.entriesPager?.waitForIdle()
                guard !Task.isCancelled, self.entriesGeneration == gen else { return }
                guard self.hasMoreEntries,
                      self.entriesList.error == nil,
                      self.entriesList.loadMoreError == nil,
                      self.needsAllEntries else {
                    return
                }
                self.entriesPager?.loadMore()
            }
        }
    }

    private func ensurePager() {
        guard entriesPager == nil else { return }
        let repo = container.indexRepository
        let targetIndexId = indexId
        entriesPager = Pager<IndexEntryBo, IndexEntryBo>(
            read: { [weak self] in
                self?.entriesList ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.entriesList
                mutate(&copy)
                self.entriesList = copy
            },
            idOf: { $0.id },
            fetchPage: { [weak self] offset in
                let cat = await MainActor.run { self?.selectedCategory ?? .subject }
                return try await repo.getEntries(
                    indexId: targetIndexId,
                    category: cat,
                    offset: offset
                )
            }
        )
    }

    // MARK: - 收藏目录（乐观切换 + 失败原地回滚）

    func toggleCollect() {
        guard !isMutatingCollect, canToggleCollection else { return }
        container.makeLoginGate().run { [weak self] in
            guard let self, !self.isMutatingCollect, self.canToggleCollection else { return }
            guard let actionSession = self.container.accountSession, actionSession.isAuthenticated else { return }
            let sessionSnapshot = actionSession.sessionState
            let previousCollected = self.isCollected
            let previousCount = self.collectCount
            let targetCollected = !previousCollected
            self.collectMutationGeneration &+= 1
            let mutationGen = self.collectMutationGeneration
            self.isCollected = targetCollected
            self.collectCount = max(0, previousCount + (targetCollected ? 1 : -1))
            self.isMutatingCollect = true

            #if DEBUG
            if self.isPreviewFixture {
                self.isMutatingCollect = false
                return
            }
            #endif

            let repo = self.container.indexRepository
            let id = self.indexId
            self.collectTask?.cancel()
            self.collectTask = Task { [weak self] in
                do {
                    let outcome = try await repo.setCollected(indexId: id, collected: targetCollected, expectedSession: actionSession)
                    guard let self,
                          mutationGen == self.collectMutationGeneration,
                          self.container.sessionState == sessionSnapshot else { return }
                    self.isMutatingCollect = false
                    if case .failed(let failure) = outcome {
                        self.collectMutationGeneration &+= 1
                        self.isCollected = previousCollected
                        self.collectCount = previousCount
                        self.postFailureNotice(failure)
                    }
                } catch {
                    guard let self,
                          mutationGen == self.collectMutationGeneration,
                          self.container.sessionState == sessionSnapshot else { return }
                    self.collectMutationGeneration &+= 1
                    self.isCollected = previousCollected
                    self.collectCount = previousCount
                    self.isMutatingCollect = false
                }
            }
        }
    }

    // MARK: - 自己的目录管理（编辑 / 删除 / 收录链接 / 评语 / 最小编辑重排）

    func openEditor() {
        guard let details, details.isOwn else { return }
        editorGeneration &+= 1
        editorDraft = IndexEditorDraft(
            title: details.title,
            description: details.description,
            isPrivate: details.isPrivate
        )
    }

    func closeEditor() {
        editorGeneration &+= 1
        editorDraft = nil
    }

    func saveEditor() {
        guard var draft = editorDraft, !draft.isSaving else { return }
        let validation = IndexTitleValidation(
            rawTitle: draft.title,
            maxLength: IndexRepository.titleMaxLength,
            isBusy: draft.isSaving
        )
        guard validation.canSubmit else { return }

        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        let ownerGen = editorGeneration
        draft.isSaving = true
        editorDraft = draft
        let title = validation.trimmed
        let desc = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPrivate = draft.isPrivate
        let repo = container.indexRepository
        let id = indexId

        Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await repo.updateIndex(
                    indexId: id,
                    title: title,
                    description: desc,
                    isPrivate: isPrivate,
                    expectedSession: actionSession
                )
                guard self.container.sessionState == sessionSnapshot else { return }
                let quota = await repo.remainingEditQuota()
                guard self.container.sessionState == sessionSnapshot else { return }
                self.remainingEditQuota = quota
                switch outcome {
                case .success:
                    if ownerGen == self.editorGeneration {
                        self.editorDraft = nil
                    }
                    self.refreshDetailsPreservingCollect()
                case .failed(let failure):
                    if ownerGen == self.editorGeneration {
                        self.editorDraft?.isSaving = false
                    }
                    self.postFailureNotice(failure)
                }
            } catch {
                if self.container.sessionState == sessionSnapshot, ownerGen == self.editorGeneration {
                    self.editorDraft?.isSaving = false
                }
            }
        }
    }

    func deleteIndex(onDeleted: @escaping @MainActor () -> Void) {
        guard !isDeletingIndex, !isDeleted, isOwn else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        isDeletingIndex = true
        let repo = container.indexRepository
        let id = indexId
        Task { [weak self] in
            guard let self else { return }
            defer { self.isDeletingIndex = false }
            do {
                let outcome = try await repo.deleteIndex(indexId: id, expectedSession: actionSession)
                guard self.container.sessionState == sessionSnapshot else { return }
                switch outcome {
                case .success:
                    self.isDeleted = true
                    onDeleted()
                case .failed(let failure):
                    self.postFailureNotice(failure)
                }
            } catch {
                return
            }
        }
    }

    func openLinkSheet(prefillClipboardText: String?) {
        guard isOwn else { return }
        linkGeneration &+= 1
        let prefill = prefillClipboardText.flatMap { BgmWeb.parseIndexLink($0)?.url } ?? ""
        linkDraft = IndexLinkDraft(text: prefill)
    }

    func closeLinkSheet() {
        linkGeneration &+= 1
        linkDraft = nil
    }

    func submitLink() {
        guard let draft = linkDraft, !draft.isAdding, let parsed = draft.parsedLink else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        let ownerGen = linkGeneration
        let target = parsed.target
        let comment = draft.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        linkDraft?.isAdding = true

        let repo = container.indexRepository
        let id = indexId
        Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await repo.addEntry(indexId: id, target: target, comment: comment, expectedSession: actionSession)
                guard self.container.sessionState == sessionSnapshot else { return }
                let quota = await repo.remainingEditQuota()
                guard self.container.sessionState == sessionSnapshot else { return }
                self.remainingEditQuota = quota
                switch outcome {
                case .success:
                    if ownerGen == self.linkGeneration {
                        self.linkDraft = nil
                    }
                    self.refreshDetailsPreservingCollect()
                    if self.selectedCategory == target.category {
                        self.fetchEntries(keepItems: true)
                    } else {
                        self.selectCategory(target.category)
                    }
                case .failed(let failure):
                    if ownerGen == self.linkGeneration {
                        self.linkDraft?.isAdding = false
                    }
                    self.postFailureNotice(failure)
                }
            } catch {
                if self.container.sessionState == sessionSnapshot, ownerGen == self.linkGeneration {
                    self.linkDraft?.isAdding = false
                }
            }
        }
    }

    func openEntryComment(_ entry: IndexEntryBo) {
        guard isOwn else { return }
        commentDraftGeneration &+= 1
        entryCommentDraft = IndexEntryCommentDraft(
            entryId: entry.id,
            entryTitle: entry.displayName,
            order: entry.order,
            original: entry.comment,
            text: entry.comment
        )
    }

    func closeEntryComment() {
        commentDraftGeneration &+= 1
        entryCommentDraft = nil
    }

    func saveEntryComment() {
        guard let draft = entryCommentDraft, draft.canSave else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        let ownerGen = commentDraftGeneration
        let trimmedComment = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        entryCommentDraft?.isSaving = true

        enqueueEntryWrite { [weak self] in
            guard let self, self.container.sessionState == sessionSnapshot else { return }
            let latestOrder = self.entriesList.items.first(where: { $0.id == draft.entryId })?.order ?? draft.order
            do {
                let outcome = try await self.container.indexRepository.updateEntry(
                    indexId: self.indexId,
                    relatedId: draft.entryId,
                    order: latestOrder,
                    comment: trimmedComment,
                    expectedSession: actionSession
                )
                guard self.container.sessionState == sessionSnapshot else { return }
                let quota = await self.container.indexRepository.remainingEditQuota()
                guard self.container.sessionState == sessionSnapshot else { return }
                self.remainingEditQuota = quota
                switch outcome {
                case .success:
                    if self.entriesPager?.isActive == true {
                        self.fetchEntries(keepItems: true)
                    } else {
                        self.entriesPager?.edit { items in
                            items.map { $0.id == draft.entryId ? $0.withComment(trimmedComment) : $0 }
                        }
                    }
                    if ownerGen == self.commentDraftGeneration {
                        self.entryCommentDraft = nil
                    }
                case .failed(let failure):
                    if ownerGen == self.commentDraftGeneration {
                        self.entryCommentDraft?.isSaving = false
                    }
                    self.postFailureNotice(failure)
                }
            } catch {
                if self.container.sessionState == sessionSnapshot, ownerGen == self.commentDraftGeneration {
                    self.entryCommentDraft?.isSaving = false
                }
            }
        }
    }

    func removeEntry(_ entry: IndexEntryBo) {
        guard isOwn else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        let repo = container.indexRepository
        let id = indexId
        Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await repo.removeEntry(indexId: id, relatedId: entry.id, expectedSession: actionSession)
                guard self.container.sessionState == sessionSnapshot else { return }
                let quota = await repo.remainingEditQuota()
                guard self.container.sessionState == sessionSnapshot else { return }
                self.remainingEditQuota = quota
                switch outcome {
                case .success:
                    self.entriesPager?.edit { items in
                        items.filter { $0.id != entry.id }
                    }
                    self.fetchEntries(keepItems: true)
                    self.refreshDetailsPreservingCollect()
                case .failed(let failure):
                    self.postFailureNotice(failure)
                }
            } catch {
                return
            }
        }
    }

    /// 原地拖拽重排：O(n²) DP 算出最少改动条数并串行写入，超 5 分钟 15 次限额或失败时安全回滚并重拉服务端真源。
    func moveEntries(from source: IndexSet, to destination: Int) {
        guard canReorder, entriesPager?.isActive != true else { return }
        let before = entriesList.items
        var reorderedItems = before
        reorderedItems.move(fromOffsets: source, toOffset: destination)
        let targetIds = reorderedItems.map(\.id)
        let currentIds = before.map(\.id)
        guard targetIds != currentIds,
              let reorder = indexReorderOf(entries: before, ids: targetIds) else {
            return
        }
        guard reorder.changes.count <= indexEditsPerWindow else {
            container.failureNotices.post(failure: .rejected(.indexEditQuotaExceeded))
            return
        }

        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        let categorySnapshot = selectedCategory
        entriesPager?.edit { _ in reorder.entries }
        #if DEBUG
        if isPreviewFixture {
            var copy = entriesList
            copy.items = reorder.entries
            entriesList = copy
            return
        }
        #endif
        isReordering = true

        enqueueEntryWrite { [weak self] in
            guard let self else { return }
            defer { self.isReordering = false }
            guard self.container.sessionState == sessionSnapshot else { return }
            do {
                let outcome = try await self.container.indexRepository.reorderEntries(
                    indexId: self.indexId,
                    changes: reorder.changes,
                    expectedSession: actionSession
                )
                guard self.container.sessionState == sessionSnapshot else { return }
                let quota = await self.container.indexRepository.remainingEditQuota()
                guard self.container.sessionState == sessionSnapshot else { return }
                self.remainingEditQuota = quota
                if case .failed(let failure) = outcome {
                    if self.selectedCategory == categorySnapshot, self.entriesPager?.isActive != true {
                        self.entriesPager?.edit { _ in before }
                    }
                    self.postFailureNotice(failure)
                    self.fetchEntries(keepItems: true)
                }
            } catch {
                if self.container.sessionState == sessionSnapshot,
                   self.selectedCategory == categorySnapshot,
                   self.entriesPager?.isActive != true {
                    self.entriesPager?.edit { _ in before }
                }
            }
        }
    }

    // MARK: - 目录留言加载、草稿与发送（严格无贴贴）

    func triggerCommentsLoad() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        commentsTask?.cancel()
        commentsGeneration &+= 1
        let gen = commentsGeneration
        if commentsLoad.valueOrNil == nil {
            commentsLoad = .pending
        }
        let repo = container.indexRepository
        let id = indexId
        commentsTask = Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await repo.getComments(indexId: id)
                guard !Task.isCancelled, gen == self.commentsGeneration else { return }
                switch outcome {
                case .success(let threads):
                    self.commentsLoad = .ready(threads, fromCache: false)
                case .failed(let failure):
                    if let existing = self.commentsLoad.valueOrNil {
                        self.commentsLoad = .ready(existing, fromCache: true)
                    } else {
                        self.commentsLoad = .failed(failure)
                    }
                }
            } catch {
                return
            }
        }
    }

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

    func requestSubmitCommentReply() {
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
            self.pendingReplySubmit = PendingIndexReplySubmit(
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
        submitCommentReply(payload: payload, turnstileToken: trimmedToken)
    }

    private func submitCommentReply(payload: PendingIndexReplySubmit, turnstileToken: String) {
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
                    box: .index(indexId: self.indexId),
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
                    self.triggerCommentsLoad()
                    self.refreshDetailsPreservingCollect()
                case .failed(let failure):
                    self.handleReplyFailure(failure)
                }
            } catch {
                // 取消时保留草稿
            }
        }
    }

    // MARK: - 内部辅助与流订阅

    private func enqueueEntryWrite(_ operation: @escaping @MainActor () async -> Void) {
        let previous = entryWriteTailTask
        let next = Task<Void, Never> { @MainActor in
            await previous?.value
            await operation()
        }
        entryWriteTailTask = next
    }

    private func startObservers() {
        if blocklistTask == nil {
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

        if marksTask == nil {
            let coordinator = container.collectionMarkCoordinator
            marksTask = Task { [weak self] in
                let stream = coordinator.observeMarks()
                for await marks in stream {
                    guard !Task.isCancelled, let self else { break }
                    if self.collectionMarks != marks {
                        self.collectionMarks = marks
                    }
                }
            }
        }
    }

    private func postFailureNotice(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }

    private func handleReplyFailure(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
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

private extension IndexEntryBo {
    func withComment(_ newComment: String) -> IndexEntryBo {
        IndexEntryBo(
            id: id,
            targetId: targetId,
            category: category,
            name: name,
            nameCn: nameCn,
            cover: cover,
            subjectType: subjectType,
            info: info,
            parentName: parentName,
            episodeSort: episodeSort,
            comment: newComment,
            order: order,
            ratingScore: ratingScore,
            ratingTotal: ratingTotal,
            date: date
        )
    }
}
