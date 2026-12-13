import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

// MARK: - 吐槽箱回复目标

/// 角色与人物吐槽箱回复面板目标：支持发新楼层（`replyTo == 0`）、针对主楼回复或引用指定楼中楼子回复。
enum MonoReplyTarget: Identifiable, Equatable, Sendable {
    case root
    case floor(
        postId: Int,
        replyToId: Int,
        floorLabel: String,
        authorName: String,
        rawQuoteContent: String,
        excerpt: String
    )

    var id: String {
        switch self {
        case .root:
            "root"
        case .floor(let postId, _, _, _, _, _):
            "floor-\(String(postId))"
        }
    }

    var replyTo: Int {
        switch self {
        case .root:
            0
        case .floor(_, let replyToId, _, _, _, _):
            replyToId
        }
    }

    var draftPostId: Int {
        switch self {
        case .root:
            0
        case .floor(let postId, _, _, _, _, _):
            postId
        }
    }

    var sheetTitle: String {
        switch self {
        case .root:
            "写留言"
        case .floor(_, _, let floorLabel, _, _, _):
            "回复 \(floorLabel)"
        }
    }
}

// MARK: - 角色 / 人物详情状态模型

/// 角色与人物详情页单一状态真源：
/// - 统一调度详情、全量出演/参与作品、声优代表角色分页、关联角色/人物分页与社区收录目录/吐槽留言；
/// - 乐观切换收藏并绑定代数防旧请求覆盖，失败原地回滚并上报 `container.failureNotices`（零成功提示）；
/// - 响应账号会话切换、绝交名单流、跨页海报收藏标记流与专注/完整模式切换。
@Observable
@MainActor
final class MonoViewModel {
    static let pageSize = 30

    let monoType: MonoType
    let id: Int
    let sourceSubjectId: Int?
    let container: AppContainer
    let markOrigin = MarkOrigin()

    // MARK: 核心详情与收藏状态

    private(set) var detailsLoad: Load<MonoDetailsBo> = .pending
    private(set) var isRefreshingDetails = false
    private(set) var isCollected = false
    private(set) var collectCount = 0
    private(set) var isMutatingCollect = false
    let previewHint: MonoPortraitHint?
    let initialAmbientPalette: CoverAmbientPalette?

    var previewPortraitURL: String? {
        previewHint?.portraitURL
    }

    var previewName: String? {
        previewHint?.name
    }

    // MARK: 出演 / 参与作品状态

    private(set) var worksLoad: Load<[MonoWorkBo]> = .pending
    private(set) var isRefreshingWorks = false
    var workFilter = MonoWorkFilter() {
        didSet {
            if workFilter != oldValue {
                worksDisplayLimit = MonoLayoutMetrics.worksInitialDisplayLimit
            }
        }
    }
    var requestedWorkSort: MonoWorkSort? {
        didSet {
            if requestedWorkSort != oldValue {
                worksDisplayLimit = MonoLayoutMetrics.worksInitialDisplayLimit
            }
        }
    }
    var worksDisplayLimit: Int = MonoLayoutMetrics.worksInitialDisplayLimit

    // MARK: 人物代表角色分页与筛选状态

    private(set) var representativeCastList = PagedList<MonoCharacterRefBo>(isLoading: true)
    private(set) var castList = PagedList<MonoCharacterRefBo>(isLoading: true)
    private(set) var castFilter = PersonCastFilter()
    private(set) var knownCastRoles: [Int: CastRole] = [:]

    // MARK: 关联角色/人物与社区区块状态

    private(set) var relationsList = PagedList<MonoRelationBo>(isLoading: true)
    private(set) var indexesList = PagedList<IndexBo>(isLoading: true)
    private(set) var commentsLoad: Load<[CommentThreadBo]> = .pending {
        didSet { refreshCommentReading() }
    }
    private(set) var isRefreshingComments = false
    private(set) var blockedUsers: BlockedUsers? {
        didSet { refreshCommentReading() }
    }
    /// 经绝交名单过滤并保留真实楼层编号的缓存楼层读模型，供全应用唯一楼层组件消费。
    private(set) var commentReading: FloorReading = FloorReading(firstIsPost: false)
    @ObservationIgnored private var commentReadingCache = FloorReadingCache(firstIsPost: false)
    private(set) var collectionMarks = CollectionMarks()

    // MARK: 二级半屏与编辑器弹窗状态

    var isVoiceActorsSheetPresented = false
    var isInfoboxSheetPresented = false
    var isAllWorksSheetPresented = false
    var isCastSheetPresented = false
    var isRelationsSheetPresented = false
    var isIndexesSheetPresented = false
    var activeCollectionEditTarget: CollectionEditTarget?
    var activeReplyTarget: MonoReplyTarget?

    // MARK: 内部任务与分页器

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasLoadedCommunityOnce = false
    @ObservationIgnored private var detailsGeneration: UInt64 = 0
    @ObservationIgnored private var worksGeneration: UInt64 = 0
    @ObservationIgnored private var commentsGeneration: UInt64 = 0
    @ObservationIgnored private var collectMutationGeneration: UInt64 = 0

    @ObservationIgnored private var detailsTask: Task<Void, Never>?
    @ObservationIgnored private var worksTask: Task<Void, Never>?
    @ObservationIgnored private var commentsTask: Task<Void, Never>?
    @ObservationIgnored private var collectTask: Task<Void, Never>?
    @ObservationIgnored private var marksObserverTask: Task<Void, Never>?
    @ObservationIgnored private var blocklistObserverTask: Task<Void, Never>?
    @ObservationIgnored private var indexWritesObserverTask: Task<Void, Never>?
    @ObservationIgnored private var monoCollectObserverTask: Task<Void, Never>?

    @ObservationIgnored private var castPager: Pager<MonoCharacterRefBo, MonoCharacterRefBo>?
    @ObservationIgnored private var relationsPager: Pager<MonoRelationBo, MonoRelationBo>?
    @ObservationIgnored private var indexesPager: Pager<IndexBo, IndexBo>?

    #if DEBUG
    @ObservationIgnored private let isPreviewFixture: Bool
    @ObservationIgnored private let previewFeaturesOverride: AppFeatures?
    #endif

    init(monoType: MonoType, id: Int, sourceSubjectId: Int? = nil, container: AppContainer) {
        self.monoType = monoType
        self.id = id
        self.sourceSubjectId = monoType == .character ? sourceSubjectId : nil
        self.container = container
        let hint = MonoPortraitHintCache.shared.hint(type: monoType, id: id)
        self.previewHint = hint
        if let rawURL = hint?.portraitURL {
            let resolver = container.mediaURLResolver
            self.initialAmbientPalette = CoverAmbientPaletteCache.shared.resolveImmediate(
                canonicalKey: resolver.canonicalCoverKey(for: rawURL),
                candidateURLs: resolver.thumbnailURLs(for: rawURL)
            )
        } else {
            self.initialAmbientPalette = nil
        }
        #if DEBUG
        self.isPreviewFixture = false
        self.previewFeaturesOverride = nil
        #endif
    }

    #if DEBUG
    init(
        previewMonoType: MonoType,
        id: Int,
        sourceSubjectId: Int? = nil,
        container: AppContainer,
        details: MonoDetailsBo,
        works: [MonoWorkBo] = [],
        castItems: [MonoCharacterRefBo] = [],
        knownCastRoles: [Int: CastRole] = [:],
        relations: [MonoRelationBo] = [],
        indexes: [IndexBo] = [],
        comments: [CommentThreadBo] = [],
        collectionMarks: CollectionMarks = CollectionMarks(),
        features: AppFeatures = AppRouter.defaultFeatures
    ) {
        self.monoType = previewMonoType
        self.id = id
        self.sourceSubjectId = previewMonoType == .character ? sourceSubjectId : nil
        self.container = container
        self.previewHint = nil
        self.initialAmbientPalette = nil
        self.detailsLoad = .ready(details, fromCache: true)
        self.isCollected = details.isCollected
        self.collectCount = details.collectCount
        self.worksLoad = .ready(works, fromCache: true)
        let initialCastList = PagedList(
            items: castItems,
            total: castItems.count,
            nextOffset: nil,
            isLoading: false
        )
        self.representativeCastList = initialCastList
        self.castList = initialCastList
        self.knownCastRoles = knownCastRoles
        let mergedRelations = MonoPresentation.mergeRelations(relations)
        self.relationsList = PagedList(
            items: mergedRelations,
            total: mergedRelations.count,
            nextOffset: nil,
            isLoading: false
        )
        self.indexesList = PagedList(
            items: indexes,
            total: indexes.count,
            nextOffset: nil,
            isLoading: false
        )
        self.commentsLoad = .ready(comments, fromCache: true)
        self.blockedUsers = BlockedUsers.none
        self.collectionMarks = collectionMarks
        self.isPreviewFixture = true
        self.previewFeaturesOverride = features
        refreshCommentReading()
    }
    #endif

    isolated deinit {
        detailsTask?.cancel()
        worksTask?.cancel()
        commentsTask?.cancel()
        collectTask?.cancel()
        marksObserverTask?.cancel()
        blocklistObserverTask?.cancel()
        indexWritesObserverTask?.cancel()
        monoCollectObserverTask?.cancel()
    }

    // MARK: 派生读取属性

    var spec: MonoTypeSpec {
        monoTypeSpec(monoType)
    }

    var isCommunityEnabled: Bool {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride.community
        }
        #endif
        return container.resolvedFeatures.community
    }

    var isPublicRatingsEnabled: Bool {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride.publicRatings
        }
        #endif
        return container.resolvedFeatures.publicRatings
    }

    var isCoverScoresEnabled: Bool {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride.coverScores
        }
        #endif
        return container.resolvedFeatures.coverScores
    }

    var effectiveFeatures: AppFeatures {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride
        }
        #endif
        return container.resolvedFeatures
    }

    var pageState: PageState<MonoDetailsBo> {
        let isInitializing: Bool
        #if DEBUG
        if isPreviewFixture {
            isInitializing = false
        } else {
            isInitializing = container.sessionState == .initializing
        }
        #else
        isInitializing = container.sessionState == .initializing
        #endif
        return resolvePageState(
            from: detailsLoad,
            isInitializing: isInitializing,
            isAuthenticated: container.isAuthenticated,
            requiresAuth: false,
            isRefreshing: isRefreshingDetails,
            isEmpty: { _ in false }
        )
    }

    var heroPresentation: MonoHeroPresentation? {
        guard let details = detailsLoad.valueOrNil else { return nil }
        return MonoPresentation.heroPresentation(
            type: monoType,
            details: details,
            works: worksLoad.valueOrNil ?? [],
            preferredSubjectId: sourceSubjectId,
            isCollected: isCollected,
            collectCount: collectCount
        )
    }

    var castRows: [MonoCastRowPresentation] {
        MonoPresentation.castRows(
            characters: castList.items,
            works: worksLoad.valueOrNil ?? [],
            filter: castFilter,
            knownRoles: knownCastRoles,
            publicRatings: isPublicRatingsEnabled
        )
    }

    var representativeCharacterItems: [MonoRepresentativeCharacterItem] {
        MonoPresentation.representativeCharacters(from: representativeCastList.items)
    }

    var shouldShowRepresentativeCharactersSection: Bool {
        guard spec.hasCastCharacters else { return false }
        if representativeCastList.isLoading
            || representativeCastList.isLoadingMore
            || representativeCastList.error != nil
            || representativeCastList.loadMoreError != nil {
            return true
        }
        return !representativeCastList.isConfirmedEmpty || representativeCastList.hasMore
    }

    var previewWorkCards: [MonoWorkCardPresentation] {
        MonoPresentation.previewWorkCards(
            owner: monoType,
            works: worksLoad.valueOrNil ?? [],
            publicRatings: isPublicRatingsEnabled,
            coverScores: isCoverScoresEnabled,
            marks: collectionMarks
        )
    }

    var worksProjection: MonoWorksProjection {
        MonoPresentation.projectWorks(
            owner: monoType,
            works: worksLoad.valueOrNil ?? [],
            filter: workFilter,
            requestedSort: requestedWorkSort,
            publicRatings: isPublicRatingsEnabled,
            coverScores: isCoverScoresEnabled,
            marks: collectionMarks
        )
    }

    var visibleCommentsLoad: Load<[CommentThreadBo]> {
        commentsLoad.shownUnder(blocked: blockedUsers)
    }

    private func refreshCommentReading() {
        let threads = commentsLoad.valueOrNil ?? []
        if commentReadingCache.update(
            threads: threads,
            opCreatorId: nil,
            sort: .floor,
            opOnly: false,
            blocked: blockedUsers
        ) {
            commentReading = commentReadingCache.reading
        }
    }

    // MARK: 生命周期与并发拉取

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true

        ensurePagers()
        startStreamObservers()

        triggerDetailsLoad(isRefresh: false)
        triggerWorksLoad(refresh: false)
        if spec.hasCastCharacters {
            castPager?.show(castFilter)
        }
        relationsPager?.show(id)
        syncCommunityVisibility(isEnabled: isCommunityEnabled)
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        collectMutationGeneration &+= 1
        collectTask?.cancel()
        collectTask = nil
        isMutatingCollect = false

        if !container.isAuthenticated, isCollected {
            isCollected = false
            collectCount = MonoPresentation.collectCountAfter(current: collectCount, collected: false)
        }

        triggerDetailsLoad(isRefresh: detailsLoad.valueOrNil != nil)
        triggerWorksLoad(refresh: true)
        if spec.hasCastCharacters {
            if castFilter != PersonCastFilter() {
                castFilter = PersonCastFilter()
                castPager?.show(PersonCastFilter())
            }
            castPager?.refresh(keepItems: true)
        }
        if isCommunityEnabled {
            triggerCommentsLoad(isRefresh: commentsLoad.valueOrNil != nil)
        }
    }

    func syncCommunityVisibility(isEnabled: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        if isEnabled {
            ensurePagers()
            if !hasLoadedCommunityOnce {
                hasLoadedCommunityOnce = true
                indexesPager?.show(id)
                triggerCommentsLoad(isRefresh: false)
            }
        } else {
            hasLoadedCommunityOnce = false
            isIndexesSheetPresented = false
            activeReplyTarget = nil
            commentsGeneration &+= 1
            commentsTask?.cancel()
            commentsTask = nil
            commentsLoad = .pending
            indexesPager?.clear()
        }
    }

    func refreshAll() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        ensurePagers()

        let dTask = makeDetailsLoadTask(isRefresh: true)
        let wTask = makeWorksLoadTask(refresh: true)
        detailsTask = dTask
        worksTask = wTask

        if spec.hasCastCharacters {
            if castFilter != PersonCastFilter() {
                castFilter = PersonCastFilter()
                castPager?.show(PersonCastFilter())
            }
            castPager?.reload(showIndicator: false) { [weak self] failure in
                self?.postRefreshFailureIfNeeded(failure)
            }
        }
        relationsPager?.reload(showIndicator: false) { [weak self] failure in
            self?.postRefreshFailureIfNeeded(failure)
        }

        var cTask: Task<Void, Never>?
        if isCommunityEnabled {
            hasLoadedCommunityOnce = true
            indexesPager?.reload(showIndicator: false) { [weak self] failure in
                self?.postRefreshFailureIfNeeded(failure)
            }
            let nextCommentsTask = makeCommentsLoadTask(isRefresh: true)
            commentsTask = nextCommentsTask
            cTask = nextCommentsTask
        }

        await dTask.value
        await wTask.value
        if let cTask {
            await cTask.value
        }
        if let castPager {
            await castPager.waitForIdle()
        }
        if let relationsPager {
            await relationsPager.waitForIdle()
        }
        if isCommunityEnabled, let indexesPager {
            await indexesPager.waitForIdle()
        }
    }

    // MARK: 分区重试与交互动作

    func retryDetails() {
        triggerDetailsLoad(isRefresh: false)
        if case .failed = worksLoad {
            triggerWorksLoad(refresh: true)
        }
    }

    func reconcileDetailsOnReappear() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted, !isMutatingCollect, detailsLoad.valueOrNil != nil else { return }
        detailsTask?.cancel()
        detailsTask = makeDetailsLoadTask(isRefresh: true, showRefreshingIndicator: false)
    }

    func retryWorks() {
        triggerWorksLoad(refresh: true)
    }

    func updateCastFilter(_ next: PersonCastFilter) {
        guard spec.hasCastCharacters, castFilter != next else { return }
        castFilter = next
        ensurePagers()
        castPager?.show(next)
    }

    func retryCasts() {
        guard spec.hasCastCharacters else { return }
        ensurePagers()
        castPager?.refresh()
    }

    func retryRepresentativeCharacters() {
        guard spec.hasCastCharacters else { return }
        ensurePagers()
        if castFilter != PersonCastFilter() {
            castFilter = PersonCastFilter()
            castPager?.show(PersonCastFilter())
        }
        castPager?.refresh()
    }

    func loadMoreRepresentativeCharacters() {
        guard spec.hasCastCharacters, castFilter == PersonCastFilter() else { return }
        castPager?.loadMore()
    }

    func loadMoreCasts() {
        castPager?.loadMore()
    }

    func retryRelations() {
        ensurePagers()
        relationsPager?.refresh()
    }

    func loadMoreRelations() {
        relationsPager?.loadMore()
    }

    func retryIndexes() {
        guard isCommunityEnabled else { return }
        ensurePagers()
        indexesPager?.refresh()
    }

    func loadMoreIndexes() {
        guard isCommunityEnabled else { return }
        indexesPager?.loadMore()
    }

    func reloadCommentsAfterReply() {
        guard isCommunityEnabled else { return }
        triggerCommentsLoad(isRefresh: commentsLoad.valueOrNil != nil)
    }

    func retryComments() {
        guard isCommunityEnabled else { return }
        triggerCommentsLoad(isRefresh: false)
    }

    func expandMoreWorks() {
        worksDisplayLimit += MonoLayoutMetrics.worksDisplayPageStep
    }

    func presentCollectionEdit(for card: MonoWorkCardPresentation) {
        let fallback = SubjectBo(
            id: card.subjectId,
            type: card.subjectType,
            name: card.title,
            nameCn: card.title,
            imageLarge: card.coverURL,
            imageCommon: card.coverURL
        )
        activeCollectionEditTarget = CollectionEditTarget(
            id: card.subjectId,
            fallbackSubject: fallback
        )
    }

    /// 乐观切换当前角色/人物收藏状态：失败回滚计数与布尔态并上报全局失败提示，成功静默落定。
    func toggleCollected() {
        #if DEBUG
        if isPreviewFixture {
            let next = !isCollected
            collectCount = MonoPresentation.collectCountAfter(current: collectCount, collected: next)
            isCollected = next
            return
        }
        #endif
        guard !isMutatingCollect, detailsLoad.valueOrNil != nil,
              let actionSession = container.accountSession, actionSession.isAuthenticated else { return }

        let previousCollected = isCollected
        let previousCount = collectCount
        let targetCollected = !previousCollected

        collectMutationGeneration &+= 1
        let mutationGen = collectMutationGeneration

        isCollected = targetCollected
        collectCount = MonoPresentation.collectCountAfter(current: previousCount, collected: targetCollected)
        isMutatingCollect = true

        let repository = container.monoRepository
        let targetType = monoType
        let targetId = id

        collectTask?.cancel()
        collectTask = Task<Void, Never> { [weak self] in
            let outcome: Outcome<Void>
            do {
                outcome = try await repository.setCollected(
                    type: targetType,
                    id: targetId,
                    collected: targetCollected,
                    expectedSession: actionSession
                )
            } catch {
                return
            }

            guard let self, mutationGen == self.collectMutationGeneration else { return }
            self.isMutatingCollect = false

            switch outcome {
            case .success:
                self.isCollected = targetCollected
            case .failed(let failure):
                self.isCollected = previousCollected
                self.collectCount = previousCount
                if failure == .notLoggedIn {
                    self.container.requestLogin()
                } else if failure != .sessionChanged {
                    self.container.failureNotices.post(failure: failure) { [weak self] in
                        self?.toggleCollected()
                    }
                }
            }
        }
    }

    // MARK: 内部加载实现

    private func ensurePagers() {
        let repository = container.monoRepository
        let monoId = id
        let ownerType = monoType

        if spec.hasCastCharacters, castPager == nil {
            castPager = Pager<MonoCharacterRefBo, MonoCharacterRefBo>(
                read: { [weak self] in
                    self?.castList ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.castList
                    mutate(&copy)
                    self.castList = copy
                    if self.castFilter == PersonCastFilter() {
                        self.representativeCastList = copy
                    }
                },
                idOf: { $0.id },
                fetchPage: { [weak self] offset in
                    let filterSnapshot = await MainActor.run {
                        self?.castFilter ?? PersonCastFilter()
                    }
                    let outcome = try await repository.getPersonCharacters(
                        id: monoId,
                        limit: MonoViewModel.pageSize,
                        offset: offset,
                        filter: filterSnapshot
                    )
                    if case .success(let page) = outcome {
                        await MainActor.run {
                            self?.recordCastPageMetadata(page: page, filter: filterSnapshot)
                        }
                    }
                    return outcome
                }
            )
        }

        if relationsPager == nil {
            relationsPager = Pager<MonoRelationBo, MonoRelationBo>(
                read: { [weak self] in
                    self?.relationsList ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.relationsList
                    mutate(&copy)
                    self.relationsList = copy
                    for relation in copy.items {
                        MonoPortraitHintCache.shared.record(
                            type: self.monoType,
                            id: relation.id,
                            portraitURL: relation.image,
                            name: relation.displayName
                        )
                    }
                },
                present: { raw in
                    MonoPresentation.mergeRelations(raw)
                },
                fetchPage: { offset in
                    try await repository.getRelations(
                        type: ownerType,
                        id: monoId,
                        limit: MonoViewModel.pageSize,
                        offset: offset
                    )
                }
            )
        }

        if indexesPager == nil {
            indexesPager = Pager<IndexBo, IndexBo>(
                read: { [weak self] in
                    self?.indexesList ?? PagedList(isLoading: false)
                },
                write: { [weak self] mutate in
                    guard let self else { return }
                    var copy = self.indexesList
                    mutate(&copy)
                    self.indexesList = copy
                },
                idOf: { $0.id },
                fetchPage: { offset in
                    try await repository.getIndexes(
                        type: ownerType,
                        id: monoId,
                        limit: MonoViewModel.pageSize,
                        offset: offset
                    )
                }
            )
        }
    }

    private func recordCastPageMetadata(
        page: PagedResult<MonoCharacterRefBo>,
        filter: PersonCastFilter
    ) {
        for item in page.items {
            MonoPortraitHintCache.shared.record(
                type: .character,
                id: item.id,
                portraitURL: item.avatarURL,
                name: item.displayName
            )
        }
        if let role = filter.role {
            var updated = knownCastRoles
            var didChange = false
            for item in page.items where updated[item.id] != role {
                updated[item.id] = role
                didChange = true
            }
            if didChange {
                knownCastRoles = updated
            }
        }
    }

    private func startStreamObservers() {
        if marksObserverTask == nil {
            let coordinator = container.collectionMarkCoordinator
            marksObserverTask = Task<Void, Never> { [weak self] in
                let stream = coordinator.observeMarks()
                for await marks in stream {
                    guard !Task.isCancelled, let self else { break }
                    if self.collectionMarks != marks {
                        self.collectionMarks = marks
                    }
                }
            }
        }

        if blocklistObserverTask == nil {
            let blocklistRepository = container.blocklistRepository
            blocklistObserverTask = Task<Void, Never> { [weak self] in
                let stream = blocklistRepository.current()
                for await blocked in stream {
                    guard !Task.isCancelled, let self else { break }
                    if self.blockedUsers != blocked {
                        self.blockedUsers = blocked
                    }
                }
            }
        }

        if indexWritesObserverTask == nil {
            let indexRepository = container.indexRepository
            indexWritesObserverTask = Task<Void, Never> { [weak self] in
                let stream = await indexRepository.writes()
                var lastCount: Int?
                for await count in stream {
                    guard !Task.isCancelled, let self else { break }
                    if let lastCount, count != lastCount, self.isCommunityEnabled {
                        self.indexesPager?.reload(showIndicator: false)
                    }
                    lastCount = count
                }
            }
        }

        if monoCollectObserverTask == nil {
            let repository = container.monoRepository
            monoCollectObserverTask = Task<Void, Never> { [weak self] in
                let stream = repository.observeCollectionChanges()
                for await change in stream {
                    guard !Task.isCancelled, let self else { break }
                    self.applyExternalMonoCollectionChange(change)
                }
            }
        }
    }

    private func applyExternalMonoCollectionChange(_ change: MonoCollectionChange) {
        guard !isMutatingCollect,
              change.type == monoType,
              change.id == id,
              case .authenticated(let session) = container.sessionState,
              session.userId == change.userId else {
            return
        }
        collectMutationGeneration &+= 1
        if let confirmedCount = change.confirmedCollectCount {
            collectCount = confirmedCount
        } else if isCollected != change.isCollected {
            collectCount = MonoPresentation.collectCountAfter(
                current: collectCount,
                collected: change.isCollected
            )
        }
        isCollected = change.isCollected
    }

    private func triggerDetailsLoad(isRefresh: Bool) {
        detailsTask?.cancel()
        detailsTask = makeDetailsLoadTask(isRefresh: isRefresh, showRefreshingIndicator: true)
    }

    private func makeDetailsLoadTask(isRefresh: Bool, showRefreshingIndicator: Bool = true) -> Task<Void, Never> {
        detailsGeneration &+= 1
        let gen = detailsGeneration
        let collectSnapshot = collectMutationGeneration
        let hadInFlightCollect = isMutatingCollect
        let repository = container.monoRepository
        let targetType = monoType
        let targetId = id

        if isRefresh && detailsLoad.valueOrNil != nil {
            if showRefreshingIndicator {
                isRefreshingDetails = true
            }
        } else {
            detailsLoad = detailsLoad.advance(to: .pending)
        }

        return Task<Void, Never> { [weak self] in
            let outcome: Outcome<MonoDetailsBo>
            do {
                outcome = try await repository.getDetails(type: targetType, id: targetId)
            } catch {
                return
            }

            guard let self, gen == self.detailsGeneration else { return }
            self.isRefreshingDetails = false

            switch outcome {
            case .success(let details):
                MonoPortraitHintCache.shared.record(
                    type: targetType,
                    id: targetId,
                    portraitURL: details.image,
                    name: details.displayName
                )
                self.detailsLoad = .ready(details, fromCache: false)
                if !hadInFlightCollect, !self.isMutatingCollect {
                    if collectSnapshot == self.collectMutationGeneration {
                        self.isCollected = details.isCollected
                        self.collectCount = details.collectCount
                    } else if details.isCollected == self.isCollected {
                        self.collectCount = details.collectCount
                    } else {
                        self.collectCount = MonoPresentation.collectCountAfter(
                            current: details.collectCount,
                            collected: self.isCollected
                        )
                    }
                }
            case .failed(let failure):
                let next: Load<MonoDetailsBo> = .failed(failure)
                if let hidden = self.detailsLoad.hiddenFailure(of: next) {
                    self.postRefreshFailureIfNeeded(hidden) { [weak self] in
                        self?.triggerDetailsLoad(isRefresh: true)
                    }
                }
                self.detailsLoad = self.detailsLoad.advance(to: next)
            }
        }
    }

    private func triggerWorksLoad(refresh: Bool) {
        worksTask?.cancel()
        worksTask = makeWorksLoadTask(refresh: refresh)
    }

    private func makeWorksLoadTask(refresh: Bool) -> Task<Void, Never> {
        worksGeneration &+= 1
        let gen = worksGeneration
        let repository = container.monoRepository
        let targetType = monoType
        let targetId = id

        if refresh && worksLoad.valueOrNil != nil {
            isRefreshingWorks = true
        } else {
            worksLoad = worksLoad.advance(to: .pending)
        }

        return Task<Void, Never> { [weak self] in
            let outcome: Outcome<[MonoWorkBo]>
            do {
                outcome = try await repository.getAllWorks(type: targetType, id: targetId, refresh: refresh)
            } catch {
                return
            }

            guard let self, gen == self.worksGeneration else { return }
            self.isRefreshingWorks = false

            switch outcome {
            case .success(let works):
                self.worksLoad = .ready(works, fromCache: false)
            case .failed(let failure):
                let next: Load<[MonoWorkBo]> = .failed(failure)
                if let hidden = self.worksLoad.hiddenFailure(of: next) {
                    self.postRefreshFailureIfNeeded(hidden) { [weak self] in
                        self?.triggerWorksLoad(refresh: true)
                    }
                }
                self.worksLoad = self.worksLoad.advance(to: next)
            }
        }
    }

    private func triggerCommentsLoad(isRefresh: Bool) {
        commentsTask?.cancel()
        commentsTask = makeCommentsLoadTask(isRefresh: isRefresh)
    }

    private func makeCommentsLoadTask(isRefresh: Bool) -> Task<Void, Never> {
        commentsGeneration &+= 1
        let gen = commentsGeneration
        let repository = container.monoRepository
        let targetType = monoType
        let targetId = id

        if isRefresh && commentsLoad.valueOrNil != nil {
            isRefreshingComments = true
        } else {
            commentsLoad = commentsLoad.advance(to: .pending)
        }

        return Task<Void, Never> { [weak self] in
            let outcome: Outcome<[CommentThreadBo]>
            do {
                outcome = try await repository.getComments(type: targetType, id: targetId)
            } catch {
                return
            }

            guard let self, gen == self.commentsGeneration else { return }
            self.isRefreshingComments = false

            switch outcome {
            case .success(let threads):
                self.commentsLoad = .ready(threads, fromCache: false)
            case .failed(let failure):
                let next: Load<[CommentThreadBo]> = .failed(failure)
                if let hidden = self.commentsLoad.hiddenFailure(of: next) {
                    self.postRefreshFailureIfNeeded(hidden) { [weak self] in
                        self?.triggerCommentsLoad(isRefresh: true)
                    }
                }
                self.commentsLoad = self.commentsLoad.advance(to: next)
            }
        }
    }

    private func postRefreshFailureIfNeeded(
        _ failure: Failure,
        retry: (@MainActor () -> Void)? = nil
    ) {
        guard failure != .sessionChanged, failure != .notLoggedIn else { return }
        container.failureNotices.post(failure: failure, retry: retry)
    }
}
