import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import SwiftUI

// MARK: - 作品详情主状态模型（SWR 并行加载 + 实时进度/收藏协调 + Pager 吐槽流）

@Observable
@MainActor
final class SubjectDetailViewModel: MainEpisodeTapHandling {
    let subjectId: Int
    let container: AppContainer
    let markOrigin = MarkOrigin()
    let coverHint: SubjectCoverHint?

    private(set) var subjectLoad: Load<SubjectBo> = .pending
    private(set) var collectionLoad: Load<UserCollectionBo?> = .pending
    private(set) var episodesLoad: Load<[EpisodeBo]> = .pending
    private(set) var relationsLoad: Load<[SubjectRelationBo]> = .pending
    private(set) var charactersLoad: Load<[RelatedCharacterBo]> = .pending
    private(set) var personsLoad: Load<[RelatedPersonBo]> = .pending

    private(set) var watchStates: [Int: EpisodeStatus] = [:]
    private(set) var watchStatesLoad: Load<[Int: EpisodeStatus]> = .pending
    private(set) var series: SubjectSeries?
    var ambientPalette: CoverAmbientPalette = .fallback
    private(set) var hasResolvedPalette = false

    private(set) var isCreatingCollection = false
    private(set) var collectionMarks = CollectionMarks()
    private(set) var blockedUsers: BlockedUsers?

    private(set) var reviewsCount: Int?
    private(set) var topicsCount: Int?
    private(set) var indexesCount: Int?
    private(set) var reviewsPreviewLoad: Load<[SlimBlogBo]> = .pending
    private(set) var topicsPreviewLoad: Load<[SubjectTopicBo]> = .pending
    private(set) var indexesPreviewLoad: Load<[IndexBo]> = .pending
    private(set) var recentCollectors: [SubjectCollectorBo] = []

    private(set) var commentFilterType: CollectionType?
    private(set) var commentsList = PagedList<CommentThreadBo>(isLoading: true)

    var mainEpisodeTap = MainEpisodeTapState()

    private let reactionCoordinator = CommentReactionCoordinator()
    @ObservationIgnored private var lastAppliedVisibleAspectRatio: Double?

    @ObservationIgnored private var commentsPager: Pager<CommentThreadBo, CommentThreadBo>?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasLoadedCommunityOnce = false
    @ObservationIgnored private var rawReviewsLoad: Load<[SlimBlogBo]> = .pending
    @ObservationIgnored private var rawTopicsLoad: Load<[SubjectTopicBo]> = .pending
    @ObservationIgnored private var rawIndexesLoad: Load<[IndexBo]> = .pending
    @ObservationIgnored private var rawRecentCollectors: [SubjectCollectorBo] = []
    @ObservationIgnored private var subjectTask: Task<Void, Never>?
    @ObservationIgnored private var collectionTask: Task<Void, Never>?
    @ObservationIgnored private var episodesTask: Task<Void, Never>?
    @ObservationIgnored private var relationsTask: Task<Void, Never>?
    @ObservationIgnored private var charactersTask: Task<Void, Never>?
    @ObservationIgnored private var personsTask: Task<Void, Never>?
    @ObservationIgnored private var seriesTask: Task<Void, Never>?
    @ObservationIgnored private var watchStateRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var communityCountsTask: Task<Void, Never>?
    @ObservationIgnored private var observerTasks: [Task<Void, Never>] = []

    #if DEBUG
    @ObservationIgnored private let isPreviewMode: Bool
    @ObservationIgnored private let previewFeaturesOverride: AppFeatures?
    #endif

    init(subjectId: Int, container: AppContainer) {
        self.subjectId = subjectId
        self.container = container
        let hint = SubjectCoverHintCache.shared.hint(for: subjectId)
        self.coverHint = hint
        if let cachedPalette = CoverAmbientPaletteCache.shared.palette(forSubjectId: subjectId) {
            self.ambientPalette = cachedPalette
            self.hasResolvedPalette = true
        } else if let rawURL = hint?.coverURL,
                  let immediate = CoverAmbientPaletteCache.shared.resolveImmediate(
                      rawURL: rawURL,
                      resolver: container.mediaURLResolver,
                      subjectId: subjectId,
                      coverQuality: container.preferences?.coverQuality ?? .default
                  ) {
            self.ambientPalette = immediate
            self.hasResolvedPalette = true
        }
        #if DEBUG
        self.isPreviewMode = false
        self.previewFeaturesOverride = nil
        #endif
        self.commentsPager = makeCommentsPager()
    }

    #if DEBUG
    init(
        previewSubject: SubjectBo,
        previewCollection: UserCollectionBo? = nil,
        previewEpisodes: [EpisodeBo] = [],
        previewWatchStates: [Int: EpisodeStatus] = [:],
        previewCharacters: [RelatedCharacterBo] = [],
        previewPersons: [RelatedPersonBo] = [],
        previewRelations: [SubjectRelationBo] = [],
        previewSeries: SubjectSeries? = nil,
        previewReviews: [SlimBlogBo] = [],
        previewTopics: [SubjectTopicBo] = [],
        previewIndexes: [IndexBo] = [],
        previewCollectors: [SubjectCollectorBo] = [],
        previewComments: [CommentThreadBo] = [],
        previewAmbientPalette: CoverAmbientPalette? = nil,
        previewFeatures: AppFeatures = AppRouter.defaultFeatures,
        container: AppContainer
    ) {
        self.subjectId = previewSubject.id
        self.container = container
        self.coverHint = nil
        self.isPreviewMode = true
        self.previewFeaturesOverride = previewFeatures
        self.blockedUsers = BlockedUsers.none
        self.subjectLoad = .ready(previewSubject, fromCache: true)
        self.collectionLoad = .ready(previewCollection, fromCache: true)
        self.episodesLoad = .ready(previewEpisodes, fromCache: true)
        self.relationsLoad = .ready(previewRelations, fromCache: true)
        self.charactersLoad = .ready(previewCharacters, fromCache: true)
        self.personsLoad = .ready(previewPersons, fromCache: true)
        self.watchStates = previewWatchStates
        self.watchStatesLoad = .ready(previewWatchStates, fromCache: true)
        self.series = previewSeries
        if let previewAmbientPalette {
            self.ambientPalette = previewAmbientPalette
            self.hasResolvedPalette = true
        }
        self.reviewsCount = max(previewReviews.count, 16)
        self.topicsCount = max(previewTopics.count, 12)
        self.indexesCount = max(previewIndexes.count, 133)
        self.rawReviewsLoad = .ready(previewReviews, fromCache: true)
        self.rawTopicsLoad = .ready(previewTopics, fromCache: true)
        self.rawIndexesLoad = .ready(previewIndexes, fromCache: true)
        self.rawRecentCollectors = previewCollectors
        self.reviewsPreviewLoad = .ready(previewReviews, fromCache: true)
        self.topicsPreviewLoad = .ready(previewTopics, fromCache: true)
        self.indexesPreviewLoad = .ready(previewIndexes, fromCache: true)
        self.recentCollectors = previewCollectors
        self.commentsList = PagedList(
            items: previewComments,
            total: previewComments.count,
            nextOffset: nil,
            isLoading: false
        )
    }
    #endif

    isolated deinit {
        subjectTask?.cancel()
        collectionTask?.cancel()
        episodesTask?.cancel()
        relationsTask?.cancel()
        charactersTask?.cancel()
        personsTask?.cancel()
        seriesTask?.cancel()
        watchStateRefreshTask?.cancel()
        communityCountsTask?.cancel()
        for task in observerTasks {
            task.cancel()
        }
    }

    // MARK: - 派生状态

    var mutatingReactionIds: Set<Int> {
        reactionCoordinator.mutatingReactionIds
    }

    var subject: SubjectBo? {
        subjectLoad.valueOrNil
    }

    var collection: UserCollectionBo? {
        collectionLoad.valueOrNil ?? nil
    }

    var effectiveFeatures: AppFeatures {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride
        }
        #endif
        return container.resolvedFeatures
    }

    var watchStatesLoaded: Bool {
        if case .ready = watchStatesLoad { true } else { false }
    }

    var watchStatesFailure: Failure? {
        if case .failed(let failure) = watchStatesLoad,
           failure != .notLoggedIn,
           failure != .sessionChanged {
            return failure
        }
        return nil
    }

    var thumbDockPresentation: SubjectThumbDockPresentation {
        SubjectThumbDockPresentation(
            subjectType: subject?.type,
            collectionLoad: collectionLoad,
            isCreatingCollection: isCreatingCollection
        )
    }

    // MARK: - 生命周期与并行拉取

    func startIfNeeded() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true

        startRuntimeObservers()
        loadSubject(refresh: false)
        loadCollection()
        loadEpisodes(refresh: false)
        loadRelations(refresh: false)
        loadCharacters(refresh: false)
        loadPersons(refresh: false)
        loadWatchStatesFromLocalAndServer()

        syncCommunityVisibility(isEnabled: effectiveFeatures.community)
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard hasStarted else { return }
        mainEpisodeTap = MainEpisodeTapState()
        reactionCoordinator.reset()
        collectionLoad = container.isAuthenticated ? .pending : .ready(nil, fromCache: true)
        watchStates = [:]
        watchStatesLoad = container.isAuthenticated ? .pending : .ready([:], fromCache: true)
        loadCollection()
        loadWatchStatesFromLocalAndServer()
        if effectiveFeatures.community {
            commentsPager?.refresh(keepItems: true)
        }
    }

    func syncCommunityVisibility(isEnabled: Bool) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard hasStarted else { return }
        if isEnabled {
            if !hasLoadedCommunityOnce {
                hasLoadedCommunityOnce = true
                loadCommunitySummary()
                commentsPager?.show(CommentFilterKey(type: commentFilterType))
            }
        } else {
            hasLoadedCommunityOnce = false
            communityCountsTask?.cancel()
            communityCountsTask = nil
            reviewsCount = nil
            topicsCount = nil
            indexesCount = nil
            rawReviewsLoad = .pending
            rawTopicsLoad = .pending
            rawIndexesLoad = .pending
            reviewsPreviewLoad = .pending
            topicsPreviewLoad = .pending
            indexesPreviewLoad = .pending
            rawRecentCollectors = []
            recentCollectors = []
            commentsPager?.clear()
        }
    }

    /// 落定封面氛围调色板并按当前可视宽高比回填缓存（仅默认竖屏比例回填 `subjectId` 首帧二级索引，防止横屏覆盖竖屏预热槽）：
    /// 首次解析直接赋值避免白闪动画，后续仅在调色板变更时平滑过渡。
    func applyResolvedPalette(
        _ palette: CoverAmbientPalette,
        visibleAspectRatio: Double? = nil,
        reducedMotion: Bool = false
    ) {
        if let visibleAspectRatio {
            lastAppliedVisibleAspectRatio = visibleAspectRatio
        }
        let canonicalKey = container.mediaURLResolver.canonicalCoverKey(
            for: subject?.coverURL ?? coverHint?.coverURL
        )
        let scopedKey = CoverAmbientPalette.aspectScopedCacheKey(
            canonicalKey: canonicalKey,
            visibleAspectRatio: visibleAspectRatio
        )
        let cacheSubjectId = CoverAmbientPalette.isDefaultHeroAspectRatio(visibleAspectRatio) ? subjectId : nil
        CoverAmbientPaletteCache.shared.store(palette, forKey: scopedKey, subjectId: cacheSubjectId)

        if !hasResolvedPalette {
            ambientPalette = palette
            hasResolvedPalette = true
            return
        }
        guard ambientPalette != palette else { return }
        let animation = ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reducedMotion)
        withAnimation(animation) {
            ambientPalette = palette
        }
    }

    private func prewarmPaletteSynchronously(for subject: SubjectBo) {
        guard let resolved = CoverAmbientPaletteCache.shared.resolveImmediate(
            rawURL: subject.coverURL,
            resolver: container.mediaURLResolver,
            subjectId: subject.id,
            coverQuality: container.preferences?.coverQuality ?? .default,
            visibleAspectRatio: lastAppliedVisibleAspectRatio
        ) else {
            return
        }
        if !hasResolvedPalette || ambientPalette != resolved {
            ambientPalette = resolved
            hasResolvedPalette = true
        }
    }

    func refreshAll() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif

        let sTask = loadSubject(refresh: true)
        let cTask = loadCollection()
        let eTask = loadEpisodes(refresh: true)
        let rTask = loadRelations(refresh: true)
        let chTask = loadCharacters(refresh: true)
        let pTask = loadPersons(refresh: true)
        let wTask = loadWatchStatesFromLocalAndServer()

        var commTask: Task<Void, Never>?
        if effectiveFeatures.community {
            hasLoadedCommunityOnce = true
            commTask = loadCommunitySummary()
            commentsPager?.reload(showIndicator: false) { [weak self] failure in
                if failure != .sessionChanged, failure != .notLoggedIn {
                    self?.container.failureNotices.post(failure: failure)
                }
            }
        }

        await sTask?.value
        await cTask?.value
        await eTask?.value
        await rTask?.value
        await chTask?.value
        await pTask?.value
        await wTask?.value
        await commTask?.value
        if effectiveFeatures.community, let commentsPager {
            await commentsPager.waitForIdle()
        }
    }

    func retrySubject() {
        loadSubject(refresh: true)
    }

    func retryEpisodes() {
        loadEpisodes(refresh: true)
    }

    func retryCharactersAndPersons() {
        loadCharacters(refresh: true)
        loadPersons(refresh: true)
    }

    func retryRelations() {
        loadRelations(refresh: true)
    }

    func retryWatchStates() {
        loadWatchStatesFromLocalAndServer()
    }

    func reloadLocalCollectionAndWatchStates() {
        Task { [weak self] in
            await self?.syncLocalCollectionAndWatchStates()
        }
    }

    // MARK: - 章节与快速推进交互（全经 LoginGate 门控）

    func makeProgressSubject() -> ProgressSubject? {
        EpisodeMutationReadiness.makeProgressSubject(
            subject: subject,
            collectionLoad: collectionLoad,
            episodesLoad: episodesLoad,
            watchStatesLoad: watchStatesLoad,
            container: container,
            onRetryCollection: { [weak self] in self?.loadCollection() },
            onRetryWatchStates: { [weak self] in self?.loadWatchStatesFromLocalAndServer() }
        )
    }

    // MARK: - 社区吐槽筛选、续取与乐观贴贴

    func selectCommentFilter(_ type: CollectionType?) {
        guard commentFilterType != type else { return }
        commentFilterType = type
        commentsPager?.show(CommentFilterKey(type: type))
    }

    func loadMoreComments() {
        commentsPager?.loadMore()
    }

    func retryComments() {
        commentsPager?.refresh()
    }

    func toggleSubjectCommentReaction(commentId: Int, value: Int?) {
        guard let previousItem = commentsList.items.findItem(id: commentId) else {
            return
        }
        let repo = container.subjectCommunityRepository
        reactionCoordinator.toggle(
            commentId: commentId,
            value: value,
            previousReactions: previousItem.reactions,
            container: container,
            applyReactions: { [weak self] reactions in
                self?.commentsPager?.edit { rawThreads in
                    rawThreads.withReactions(itemId: commentId, reactions: reactions)
                }
            },
            performMutation: { actionSession in
                try await repo.setCommentReaction(commentId: commentId, value: value, expectedSession: actionSession)
            }
        )
    }

    // MARK: - 内部流订阅

    private nonisolated struct CommentFilterKey: Hashable, Sendable {
        let type: CollectionType?
    }

    private func makeCommentsPager() -> Pager<CommentThreadBo, CommentThreadBo> {
        let subjectId = self.subjectId
        let communityRepo = container.subjectCommunityRepository
        return Pager(
            read: { [weak self] in
                self?.commentsList ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                mutate(&self.commentsList)
            },
            idOf: { $0.anchor.id },
            present: { [weak self] raw in
                guard let blocked = self?.blockedUsers else { return [] }
                return raw.compactMap { $0.visibleThread(blocked: blocked) }
            },
            fetchPage: { [weak self] offset in
                let (filter, readStartEpoch) = await MainActor.run {
                    (self?.commentFilterType, self?.reactionCoordinator.reactionMutationEpoch ?? 0)
                }
                return try await outcomeOf {
                    let page = try await communityRepo.getComments(
                        subjectId: subjectId,
                        type: filter,
                        limit: 20,
                        offset: offset
                    )
                    let reconciledItems = await MainActor.run {
                        self?.reactionCoordinator.reconcile(
                            threads: page.items,
                            readStartEpoch: readStartEpoch
                        ) ?? page.items
                    }
                    return PagedResult(
                        items: reconciledItems,
                        total: page.total,
                        nextOffset: page.nextOffset
                    )
                }
            }
        )
    }

    private func advanceAndReport<T>(_ current: inout Load<T>, to next: Load<T>) {
        if let hiddenFailure = current.hiddenFailure(of: next),
           hiddenFailure != .sessionChanged,
           hiddenFailure != .notLoggedIn {
            container.failureNotices.post(failure: hiddenFailure)
        }
        current = current.advance(to: next)
    }

    @discardableResult
    private func loadSubject(refresh: Bool) -> Task<Void, Never>? {
        subjectTask?.cancel()
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            let stream = repo.getSubject(id: id, refresh: refresh)
            for await next in stream {
                guard !Task.isCancelled, let self else { break }
                if case .ready(let loadedSubject, _) = next {
                    SubjectCoverHintCache.shared.record(
                        subjectId: loadedSubject.id,
                        coverURL: loadedSubject.coverURL,
                        displayName: loadedSubject.displayName
                    )
                    self.prewarmPaletteSynchronously(for: loadedSubject)
                }
                self.advanceAndReport(&self.subjectLoad, to: next)
                if case .ready = next {
                    self.recomputeSeriesIfReady()
                }
            }
        }
        subjectTask = task
        return task
    }

    @discardableResult
    private func loadCollection() -> Task<Void, Never>? {
        collectionTask?.cancel()
        if !container.isAuthenticated {
            collectionLoad = .ready(nil, fromCache: true)
            return nil
        }
        if case .failed = collectionLoad {
            collectionLoad = .pending
        }
        let store = container.collectionStore
        let id = subjectId
        let task = Task { [weak self] in
            let stream = store.getCollection(subjectId: id)
            for await next in stream {
                guard !Task.isCancelled, let self else { break }
                if case .failed(.notLoggedIn) = next {
                    self.collectionLoad = .ready(nil, fromCache: true)
                } else {
                    self.advanceAndReport(&self.collectionLoad, to: next)
                    if case .ready(nil, let fromCache) = next, !fromCache {
                        if case .ready = self.watchStatesLoad {
                            // 保留既有就绪状态
                        } else {
                            self.watchStates = [:]
                            self.watchStatesLoad = .ready([:], fromCache: false)
                        }
                    }
                }
            }
        }
        collectionTask = task
        return task
    }

    @discardableResult
    private func loadEpisodes(refresh: Bool) -> Task<Void, Never>? {
        episodesTask?.cancel()
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            let stream = repo.getEpisodes(subjectId: id, refresh: refresh)
            for await next in stream {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.episodesLoad, to: next)
            }
        }
        episodesTask = task
        return task
    }

    @discardableResult
    private func loadRelations(refresh: Bool) -> Task<Void, Never>? {
        relationsTask?.cancel()
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            let stream = repo.getRelations(subjectId: id, refresh: refresh)
            for await next in stream {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.relationsLoad, to: next)
                if case .ready = next {
                    self.recomputeSeriesIfReady()
                }
            }
        }
        relationsTask = task
        return task
    }

    @discardableResult
    private func loadCharacters(refresh: Bool) -> Task<Void, Never>? {
        charactersTask?.cancel()
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            let stream = repo.getCharacters(subjectId: id, refresh: refresh)
            for await next in stream {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.charactersLoad, to: next)
            }
        }
        charactersTask = task
        return task
    }

    @discardableResult
    private func loadPersons(refresh: Bool) -> Task<Void, Never>? {
        personsTask?.cancel()
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            let stream = repo.getPersons(subjectId: id, refresh: refresh)
            for await next in stream {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.personsLoad, to: next)
            }
        }
        personsTask = task
        return task
    }

    private func recomputeSeriesIfReady() {
        guard let subject,
              subject.type.concreteOrNil != nil,
              let relations = relationsLoad.valueOrNil else {
            return
        }
        seriesTask?.cancel()
        let subjectId = subject.id
        let type = subject.type
        seriesTask = Task { [weak self] in
            guard let self else { return }
            let resolved = await self.container.subjectRepository.getSeries(
                subjectId: subjectId,
                type: type,
                relations: relations
            )
            if !Task.isCancelled {
                self.series = resolved
            }
        }
    }

    @discardableResult
    private func loadWatchStatesFromLocalAndServer() -> Task<Void, Never>? {
        watchStateRefreshTask?.cancel()
        guard container.isAuthenticated else {
            watchStates = [:]
            watchStatesLoad = .ready([:], fromCache: true)
            return nil
        }
        if case .ready = watchStatesLoad {
            // 保留既有就绪快照直至服务端返回最新状态
        } else {
            watchStatesLoad = .pending
        }
        let task = Task { [weak self] in
            guard let self else { return }
            let session: AccountSession
            do {
                session = try await self.container.tokenStore.requireSession()
            } catch is CancellationError {
                return
            } catch {
                if !self.container.isAuthenticated {
                    self.watchStates = [:]
                    self.watchStatesLoad = .ready([:], fromCache: true)
                } else if case .ready = self.watchStatesLoad {
                    // 保留既有就绪状态
                } else if let failure = try? classifyFailure(error) {
                    self.watchStatesLoad = .failed(failure)
                }
                return
            }

            if let ledger = try? await self.container.watchStateStore.watchHistoryLedger(
                subjectIds: [self.subjectId],
                session: session
            ),
               ledger.current.contains(self.subjectId),
               let cached = try? await self.container.watchStateStore.cachedWatchStates(
                   subjectId: self.subjectId,
                   expectedSession: session
               ) {
                self.watchStates = cached
                self.watchStatesLoad = .ready(cached, fromCache: true)
            }

            do {
                let outcome = try await self.container.watchStateStore.refreshEpisodeWatchStates(
                    subjectId: self.subjectId,
                    expectedSession: session
                )
                guard !Task.isCancelled else { return }
                switch outcome {
                case .success(let refreshed):
                    let latest = (try? await self.container.watchStateStore.cachedWatchStates(
                        subjectId: self.subjectId,
                        expectedSession: session
                    )) ?? refreshed
                    guard !Task.isCancelled else { return }
                    self.watchStates = latest
                    self.watchStatesLoad = .ready(latest, fromCache: false)
                case .failed(.http(status: 404, _)):
                    let latest = (try? await self.container.watchStateStore.cachedWatchStates(
                        subjectId: self.subjectId,
                        expectedSession: session
                    )) ?? [:]
                    guard !Task.isCancelled else { return }
                    self.watchStates = latest
                    self.watchStatesLoad = .ready(latest, fromCache: false)
                case .failed(.notLoggedIn):
                    self.watchStates = [:]
                    self.watchStatesLoad = .ready([:], fromCache: true)
                case .failed(let failure):
                    if case .ready(nil, let fromCache) = self.collectionLoad, !fromCache {
                        self.watchStates = [:]
                        self.watchStatesLoad = .ready([:], fromCache: false)
                    } else if case .ready(let existing, _) = self.watchStatesLoad {
                        self.watchStatesLoad = .ready(existing, fromCache: true)
                    } else {
                        self.watchStatesLoad = .failed(failure)
                    }
                }
            } catch {
                return
            }
        }
        watchStateRefreshTask = task
        return task
    }

    func retryCommunitySummary() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        if case .failed = rawReviewsLoad {
            rawReviewsLoad = .pending
            reviewsPreviewLoad = .pending
        }
        if case .failed = rawTopicsLoad {
            rawTopicsLoad = .pending
            topicsPreviewLoad = .pending
        }
        if case .failed = rawIndexesLoad {
            rawIndexesLoad = .pending
            indexesPreviewLoad = .pending
        }
        loadCommunitySummary()
    }

    @discardableResult
    private func loadCommunitySummary() -> Task<Void, Never>? {
        communityCountsTask?.cancel()
        let subjectId = self.subjectId
        let repo = container.subjectCommunityRepository
        let task = Task { [weak self] in
            async let reviewsOutcome: Outcome<PagedResult<SlimBlogBo>>? = try? outcomeOf {
                try await repo.getReviews(subjectId: subjectId, limit: 3, offset: 0)
            }
            async let topicsOutcome: Outcome<PagedResult<SubjectTopicBo>>? = try? outcomeOf {
                try await repo.getTopics(subjectId: subjectId, limit: 3, offset: 0)
            }
            async let indexesOutcome: Outcome<PagedResult<IndexBo>>? = try? outcomeOf {
                try await repo.getIndexes(subjectId: subjectId, limit: 3, offset: 0)
            }
            async let collectorsTask = try? repo.getCollectors(subjectId: subjectId, type: .doing, limit: 8, offset: 0)

            let (reviewsRes, topicsRes, indexesRes, doingCollectors) = await (
                reviewsOutcome,
                topicsOutcome,
                indexesOutcome,
                collectorsTask
            )
            guard !Task.isCancelled else { return }

            let rawCollectors: [SubjectCollectorBo]
            if let doingCollectors, !doingCollectors.items.isEmpty {
                rawCollectors = doingCollectors.items
            } else if let fallback = try? await repo.getCollectors(subjectId: subjectId, type: nil, limit: 8, offset: 0) {
                rawCollectors = fallback.items
            } else {
                rawCollectors = []
            }
            guard !Task.isCancelled, let self else { return }

            if let reviewsRes {
                switch reviewsRes {
                case .success(let page):
                    self.reviewsCount = page.total
                    self.advanceAndReport(&self.rawReviewsLoad, to: .ready(page.items, fromCache: false))
                case .failed(let failure):
                    self.advanceAndReport(&self.rawReviewsLoad, to: .failed(failure))
                }
            }
            if let topicsRes {
                switch topicsRes {
                case .success(let page):
                    self.topicsCount = page.total
                    self.advanceAndReport(&self.rawTopicsLoad, to: .ready(page.items, fromCache: false))
                case .failed(let failure):
                    self.advanceAndReport(&self.rawTopicsLoad, to: .failed(failure))
                }
            }
            if let indexesRes {
                switch indexesRes {
                case .success(let page):
                    self.indexesCount = page.total
                    self.advanceAndReport(&self.rawIndexesLoad, to: .ready(page.items, fromCache: false))
                case .failed(let failure):
                    self.advanceAndReport(&self.rawIndexesLoad, to: .failed(failure))
                }
            }
            self.rawRecentCollectors = rawCollectors
            self.applyCommunityBlocklistFilter()
        }
        communityCountsTask = task
        return task
    }

    private func applyCommunityBlocklistFilter() {
        guard let blocked = blockedUsers else {
            reviewsPreviewLoad = filteredPreviewLoad(rawReviewsLoad, hiding: nil)
            topicsPreviewLoad = filteredPreviewLoad(rawTopicsLoad, hiding: nil)
            indexesPreviewLoad = filteredPreviewLoad(rawIndexesLoad, hiding: nil)
            recentCollectors = []
            return
        }
        reviewsPreviewLoad = filteredPreviewLoad(rawReviewsLoad) { !blocked.hides($0.author?.id) }
        topicsPreviewLoad = filteredPreviewLoad(rawTopicsLoad) { !blocked.hides($0.creator?.id) }
        indexesPreviewLoad = filteredPreviewLoad(rawIndexesLoad) { !blocked.hides($0.creator?.id) }
        recentCollectors = rawRecentCollectors.filter { !blocked.hides($0.user.id) }
    }

    private func filteredPreviewLoad<Item: Sendable>(
        _ raw: Load<[Item]>,
        hiding keep: ((Item) -> Bool)?
    ) -> Load<[Item]> {
        switch raw {
        case .pending:
            return .pending
        case .failed(let failure):
            return .failed(failure)
        case .ready(let items, let fromCache):
            guard let keep else { return .pending }
            return .ready(items.filter(keep), fromCache: fromCache)
        }
    }

    private func startRuntimeObservers() {
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()

        let epTap = container.epTapCoordinator
        let collectionStore = container.collectionStore
        let watchStateStore = container.watchStateStore
        let markCoordinator = container.collectionMarkCoordinator
        let blocklistRepo = container.blocklistRepository
        let indexRepo = container.indexRepository

        observerTasks.append(Task { [weak self] in
            let stream = watchStateStore.observeLocalChanges()
            for await changedIds in stream {
                guard !Task.isCancelled, let self else { break }
                if changedIds.contains(self.subjectId) {
                    await self.syncLocalCollectionAndWatchStates()
                }
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = epTap.observePending()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.syncLocalCollectionAndWatchStates()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = epTap.observeCreatingCollection()
            for await creatingSet in stream {
                guard !Task.isCancelled, let self else { break }
                self.isCreatingCollection = creatingSet.contains(self.subjectId)
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = epTap.observeActive()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.syncLocalCollectionAndWatchStates()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = collectionStore.observeLocalChanges()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.syncLocalCollectionAndWatchStates()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = markCoordinator.observeMarks()
            for await marks in stream {
                guard !Task.isCancelled, let self else { break }
                self.collectionMarks = marks
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = blocklistRepo.current()
            for await blocked in stream {
                guard !Task.isCancelled, let self else { break }
                self.blockedUsers = blocked
                self.applyCommunityBlocklistFilter()
                self.commentsPager?.represent()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = await indexRepo.writes()
            var lastCount: Int?
            for await count in stream {
                guard !Task.isCancelled, let self else { break }
                if let lastCount, count != lastCount, self.effectiveFeatures.community {
                    self.loadCommunitySummary()
                }
                lastCount = count
            }
        })
    }

    private func syncLocalCollectionAndWatchStates() async {
        guard container.isAuthenticated else {
            collectionLoad = .ready(nil, fromCache: true)
            watchStates = [:]
            watchStatesLoad = .ready([:], fromCache: true)
            return
        }
        do {
            if let localCollection = try await container.collectionStore.cachedCollection(subjectId: subjectId) {
                collectionLoad = .ready(localCollection, fromCache: true)
            } else if case .ready(.some, _) = collectionLoad {
                collectionLoad = .ready(nil, fromCache: true)
            }
        } catch {
            // 读取失败时保留现有状态
        }
        if let localStates = try? await container.watchStateStore.cachedWatchStates(subjectId: subjectId) {
            if case .ready(_, let fromCache) = watchStatesLoad {
                watchStates = localStates
                watchStatesLoad = .ready(localStates, fromCache: fromCache)
            } else if let session = try? await container.tokenStore.requireSession(),
                      let ledger = try? await container.watchStateStore.watchHistoryLedger(
                          subjectIds: [subjectId],
                          session: session
                      ),
                      ledger.current.contains(subjectId) {
                watchStates = localStates
                watchStatesLoad = .ready(localStates, fromCache: true)
            }
        }
    }
}
