import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 顶层全站搜索控制台单一状态模型：
/// - 专职探索页与全局入口的全站搜索（与进度页原地搜索彻底解耦）；
/// - 统一经 `reduceSearchForm(_:intent:)` 驱动作品按排序分槽 `Pager`（支撑左右 1:1 跟手滑切排序零闪烁缓存）、角色/人物分页器、账号隔离搜索历史、标签目录建议与探索页图钉。
@Observable
@MainActor
final class SearchViewModel: SearchFilterSheetController {
    private struct SubjectBaseQueryKey: Equatable {
        let scope: SearchScope
        let query: String
        let subjectType: SubjectType?
        let filters: SearchFilters

        init(form: SearchForm) {
            self.scope = form.scope
            self.query = form.applied.query
            self.subjectType = form.applied.subjectType
            self.filters = form.applied.filters
        }
    }

    let container: AppContainer
    let hostMode: SearchHostMode
    let markOrigin = MarkOrigin()

    #if DEBUG
    @ObservationIgnored let isPreviewMode: Bool
    #endif

    private var allowsAllSubjectTypes: Bool {
        hostMode == .globalOverlay
    }

    // MARK: - 全站搜索状态

    private(set) var form: SearchForm
    private(set) var validationErrors: [SearchValidationError]
    private(set) var searchGeneration = 0
    private(set) var subjectResultsBySort: [SearchSort: PagedList<SubjectBo>] = [:]
    private(set) var characterResults = PagedList<RelatedCharacterBo>(isLoading: false)
    private(set) var personResults = PagedList<RelatedPersonBo>(isLoading: false)
    private(set) var recentSearches: [String] = []
    private(set) var catalogSuggestions: [TagCatalogEntry] = []
    private(set) var collectionMarks = CollectionMarks()
    private(set) var currentExploreLayout: [ShelfEntry] = []

    var panelQuery: String = "" {
        didSet {
            guard oldValue != panelQuery else { return }
            catalogSuggestions = []
            scheduleCatalogSearch()
        }
    }

    // MARK: - 内部任务与分页器

    @ObservationIgnored private var subjectPagersBySort: [SearchSort: Pager<SubjectBo, SubjectBo>] = [:]
    @ObservationIgnored private var subjectCriteriaBySort: [SearchSort: SearchCriteria] = [:]
    @ObservationIgnored private var activeSubjectBaseKey: SubjectBaseQueryKey?
    @ObservationIgnored private var characterPager: Pager<RelatedCharacterBo, RelatedCharacterBo>?
    @ObservationIgnored private var personPager: Pager<RelatedPersonBo, RelatedPersonBo>?

    @ObservationIgnored private var hasPerformedInitialLaunch = false
    @ObservationIgnored private var pendingInitialGlobalSubmit: Bool
    @ObservationIgnored private var pendingOpenFiltersOnStart: Bool
    @ObservationIgnored private var lastVisibilityGeneration: UInt64?
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private var filterRound: UInt64 = 0
    @ObservationIgnored private var catalogSearchTask: Task<Void, Never>?
    @ObservationIgnored private var catalogRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var layoutObserverTask: Task<Void, Never>?
    @ObservationIgnored private var observedLayoutSubjectType: SubjectType?
    @ObservationIgnored private var marksObserverTask: Task<Void, Never>?

    // MARK: - 供 `@Bindable` 与顶栏消费的计算属性

    var scopeSelection: SearchScope {
        get { form.scope }
        set { onScopeChanged(newValue) }
    }

    var filterSheetDraft: SearchFilters {
        form.filterDraft ?? SearchFilters()
    }

    var filterSheetSubjectType: SubjectType? {
        form.applied.subjectType.concreteOrNil
    }

    var filterSheetAllowsSubjectTypeChange: Bool {
        true
    }

    var filterSheetSubjectTypeOptions: [SubjectType?] {
        SearchPresentation.subjectTypeFilterOptions(allowsAllSubjectTypes: allowsAllSubjectTypes)
    }

    var isFilterSheetPresented: Bool {
        get { !form.scope.isMono && form.filterDraft != nil }
        set {
            if !newValue && form.filterDraft != nil {
                onFiltersDismissed()
            }
        }
    }

    func subjectResults(for sort: SearchSort) -> PagedList<SubjectBo> {
        if let existing = subjectResultsBySort[sort] {
            return existing
        }
        return PagedList(isLoading: form.isActive && !form.scope.isMono)
    }

    // MARK: - 纯初始化（零网络 / 零数据库 / 零异步副作用）

    init(
        context: SearchLaunchContext,
        hostMode: SearchHostMode = .globalOverlay,
        container: AppContainer
    ) {
        self.container = container
        self.hostMode = hostMode
        let initial = Self.resolveInitialLaunch(
            context,
            allowsAllSubjectTypes: hostMode == .globalOverlay
        )
        self.form = initial.form
        self.validationErrors = initial.errors
        self.pendingInitialGlobalSubmit = initial.shouldAutoSubmitGlobal
        self.pendingOpenFiltersOnStart = context.openFiltersInitially
        #if DEBUG
        self.isPreviewMode = false
        #endif
    }

    #if DEBUG
    private init(
        previewContainer: AppContainer,
        hostMode: SearchHostMode = .globalOverlay,
        form: SearchForm,
        recentSearches: [String] = [],
        subjectResultsBySort: [SearchSort: PagedList<SubjectBo>] = [:],
        collectionMarks: CollectionMarks = CollectionMarks()
    ) {
        self.container = previewContainer
        self.hostMode = hostMode
        self.form = form
        self.validationErrors = []
        self.pendingInitialGlobalSubmit = false
        self.pendingOpenFiltersOnStart = false
        self.recentSearches = recentSearches
        self.subjectResultsBySort = subjectResultsBySort
        self.collectionMarks = collectionMarks
        self.isPreviewMode = true
    }
    #endif

    isolated deinit {
        cancelAllTasks()
    }

    // MARK: - 生命周期与流订阅

    func start() {
        #if DEBUG
        if isPreviewMode { return }
        #endif

        handleContentVisibilityChanged(container.contentVisibilityGeneration)
        ensureMonoPagersConfigured()

        if !hasPerformedInitialLaunch {
            hasPerformedInitialLaunch = true
            if pendingInitialGlobalSubmit {
                pendingInitialGlobalSubmit = false
                submit(form, writeHistory: false)
            }
            if pendingOpenFiltersOnStart {
                pendingOpenFiltersOnStart = false
                onFiltersOpened()
            }
        }

        guard !isObserving else { return }
        isObserving = true

        let markCoordinator = container.collectionMarkCoordinator
        marksObserverTask = Task { [weak self] in
            let stream = markCoordinator.observeMarks()
            for await marks in stream {
                guard !Task.isCancelled else { break }
                self?.collectionMarks = marks
            }
        }

        reloadRecentSearches()
        syncExploreLayoutObservation()
    }

    func stop() {
        guard isObserving else { return }
        isObserving = false
        cancelAllTasks()
    }

    func handleSessionStateChanged(_ state: SessionState) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        _ = state
        reloadRecentSearches()
    }

    func handleContentVisibilityChanged(_ generation: UInt64) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let previous = lastVisibilityGeneration
        lastVisibilityGeneration = generation
        guard let previous, previous != generation else { return }
        clearAllSubjectPagers()
        characterPager?.clear()
        personPager?.clear()
        characterPager = nil
        personPager = nil
        characterResults = PagedList(isLoading: false)
        personResults = PagedList(isLoading: false)
        if form.isActive {
            submit(form, writeHistory: false)
        }
    }

    // MARK: - 表单事件分发（唯一真源 `reduceSearchForm`）

    func onQueryChanged(_ value: String) {
        dispatch(.queryChanged(value))
    }

    func onQueryCleared() {
        dispatch(.queryCleared)
    }

    func onSearchSubmitted() {
        dispatch(.searchSubmitted)
    }

    func onScopeChanged(_ scope: SearchScope) {
        if !allowsAllSubjectTypes {
            guard case .subjects(let type) = scope else { return }
            let concrete = type.concreteOrNil ?? form.applied.subjectType.concreteOrNil ?? .anime
            dispatch(.scopeChanged(.subjects(concrete)))
            return
        }
        dispatch(.scopeChanged(scope))
    }

    func onSortChanged(_ sort: SearchSort) {
        dispatch(.sortChanged(sort))
    }

    func onFiltersOpened() {
        guard !form.scope.isMono else { return }
        filterRound &+= 1
        let round = filterRound
        dispatch(.filtersOpened)
        panelQuery = ""
        catalogSuggestions = []
        refreshTagCatalogIfNeeded(for: form.applied.subjectType, expectedRound: round)
    }

    func onFiltersDismissed() {
        dispatch(.filtersDismissed)
        panelQuery = ""
        catalogSuggestions = []
    }

    func onFiltersSaved() {
        dispatch(.filtersSaved)
        panelQuery = ""
        catalogSuggestions = []
    }

    func onFilterSheetSubjectTypeSelected(_ type: SubjectType?) {
        let resolvedType: SubjectType? = allowsAllSubjectTypes
            ? type.concreteOrNil
            : (type.concreteOrNil ?? form.applied.subjectType.concreteOrNil ?? .anime)
        let reduction = applyFilterSheetSubjectType(resolvedType, to: form)
        applyReduction(reduction)
        panelQuery = ""
        catalogSuggestions = []
        filterRound &+= 1
        refreshTagCatalogIfNeeded(for: resolvedType, expectedRound: filterRound)
    }

    func onDraftDimensionToggled(_ dimension: SearchDimension, option: SearchDimensionOption) {
        dispatch(.draftDimensionToggled(dimension, option))
    }

    func onDraftWordPicked(_ word: String, pick: WordPick) {
        dispatch(.draftWordPicked(word, pick))
    }

    func onDraftTagRemoved(_ tag: TagFilter) {
        dispatch(.draftTagRemoved(tag))
    }

    func onDraftAirtimeChanged(_ airtime: SearchAirtime?) {
        dispatch(.draftAirtimeChanged(airtime))
    }

    func onDraftCleared() {
        dispatch(.draftCleared)
    }

    func onPresetSelected(_ preset: SearchFacetPreset) {
        let targetCriteria = preset.criteria(for: form.applied.subjectType)
        let reduction = applyPresetCriteria(targetCriteria, title: preset.title, to: form)
        applyReduction(reduction)
    }

    func onResetActiveFilters() {
        var cleared = form.applied.clearingAdditionalFilters()
        if !allowsAllSubjectTypes {
            cleared.subjectType = cleared.subjectType.concreteOrNil ?? .anime
        }
        let nextScope: SearchScope = allowsAllSubjectTypes
            ? form.scope
            : .subjects(cleared.subjectType)
        let nextForm = SearchForm(
            draftQuery: form.draftQuery,
            applied: cleared,
            scope: nextScope,
            filterDraft: nil,
            title: nil
        )
        submit(nextForm, writeHistory: false)
    }

    func onHistoryClicked(_ keyword: String) {
        dispatch(.historyClicked(keyword))
    }

    func clearHistory() {
        #if DEBUG
        if isPreviewMode {
            recentSearches = []
            return
        }
        #endif
        let repo = container.searchRepository
        Task { [weak self] in
            guard let outcome = try? await repo.clearRecentSearches() else { return }
            switch outcome {
            case .success:
                self?.recentSearches = []
            case .failed(let failure):
                self?.container.failureNotices.post(failure: failure)
            }
        }
    }

    // MARK: - 探索页模块固定切换（收纳于筛选面板，保持结果页顶栏左右 1:1 对称使波轮严格居中）

    var explorePinState: SearchExplorePinState {
        SearchPresentation.resolveExplorePinState(
            scope: form.scope,
            query: form.applied.query,
            subjectType: form.applied.subjectType,
            sort: form.applied.sort,
            draftFilters: form.filterDraft ?? form.applied.filters,
            appliedCriteria: form.applied,
            title: form.title,
            exploreLayout: currentExploreLayout
        )
    }

    var canToggleExplorePin: Bool {
        explorePinState.canTogglePin
    }

    var isPinnedToExplore: Bool {
        explorePinState.isPinned
    }

    func onToggleExplorePin() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let pinState = explorePinState
        guard pinState.canTogglePin,
              let concreteType = pinState.concreteSubjectType,
              let targetCriteria = pinState.targetCriteria else {
            return
        }
        let existing = pinState.existingShelf
        let shelfName = pinState.resolvedShelfName
        let layoutRepo = container.exploreLayoutRepository

        Task { [weak self] in
            do {
                if let existing {
                    try await layoutRepo.hide(type: concreteType, id: existing.id)
                } else {
                    try await layoutRepo.pin(criteria: targetCriteria, name: shelfName)
                }
            } catch is CancellationError {
                return
            } catch {
                if let failure = try? classifyStorageFailure(error) {
                    self?.container.failureNotices.post(failure: failure)
                }
            }
        }
    }

    // MARK: - 分页动作与海报收藏态

    func retryActiveSearch(sort: SearchSort? = nil) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard form.isActive else { return }
        switch form.scope {
        case .subjects:
            let targetSort = sort ?? form.applied.effectiveSort
            let criteria = subjectCriteriaBySort[targetSort] ?? criteriaForSort(targetSort)
            subjectCriteriaBySort[targetSort] = criteria
            subjectPager(for: targetSort).show(criteria)
        case .character, .person:
            submit(form, writeHistory: false)
        }
    }

    func refreshActiveSearch(sort: SearchSort? = nil) async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard form.isActive else { return }
        ensureMonoPagersConfigured()
        switch form.scope {
        case .subjects:
            let targetSort = sort ?? form.applied.effectiveSort
            let criteria = subjectCriteriaBySort[targetSort] ?? criteriaForSort(targetSort)
            subjectCriteriaBySort[targetSort] = criteria
            let pager = subjectPager(for: targetSort)
            pager.reload(showIndicator: false) { [weak self] failure in
                self?.container.failureNotices.post(failure: failure)
            }
            await pager.waitForIdle()
        case .character:
            characterPager?.reload(showIndicator: false) { [weak self] failure in
                self?.container.failureNotices.post(failure: failure)
            }
            await characterPager?.waitForIdle()
        case .person:
            personPager?.reload(showIndicator: false) { [weak self] failure in
                self?.container.failureNotices.post(failure: failure)
            }
            await personPager?.waitForIdle()
        }
    }

    func loadMoreActiveResults(sort: SearchSort? = nil) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        ensureMonoPagersConfigured()
        switch form.scope {
        case .subjects:
            let targetSort = sort ?? form.applied.effectiveSort
            subjectPagersBySort[targetSort]?.loadMore()
        case .character:
            characterPager?.loadMore()
        case .person:
            personPager?.loadMore()
        }
    }

    func currentCollectionMark(for subjectId: Int) -> CollectionType? {
        collectionMarks.pending(for: subjectId)?.type ?? collectionMarks.types[subjectId]
    }

    func hasPendingCollectionMark(for subjectId: Int) -> Bool {
        collectionMarks.pending(for: subjectId) != nil
    }

    // MARK: - 内部实现

    private static func resolveInitialLaunch(
        _ context: SearchLaunchContext,
        allowsAllSubjectTypes: Bool
    ) -> (
        form: SearchForm,
        errors: [SearchValidationError],
        shouldAutoSubmitGlobal: Bool
    ) {
        let trimmedInitialQuery = context.initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = context.initialTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = (trimmedTitle?.isEmpty == false) ? trimmedTitle : nil
        if var seeded = context.initialCriteria {
            if !allowsAllSubjectTypes {
                seeded.subjectType = seeded.subjectType.concreteOrNil ?? .anime
            }
            if seeded.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !trimmedInitialQuery.isEmpty {
                seeded.query = trimmedInitialQuery
            }
            switch normalizeSearchCriteria(seeded) {
            case .valid(let valid):
                let nextForm = SearchForm(
                    draftQuery: valid.query.isEmpty ? context.initialQuery : valid.query,
                    applied: valid,
                    scope: .subjects(valid.subjectType),
                    title: resolvedTitle
                )
                return (nextForm, [], nextForm.isActive)
            case .invalid(let errors):
                if !allowsAllSubjectTypes {
                    let fallbackType = seeded.subjectType.concreteOrNil ?? .anime
                    let fallbackForm = SearchForm(
                        draftQuery: context.initialQuery,
                        applied: SearchCriteria(subjectType: fallbackType),
                        scope: .subjects(fallbackType),
                        title: resolvedTitle
                    )
                    return (fallbackForm, errors, fallbackForm.isActive)
                }
                return (SearchForm(draftQuery: context.initialQuery), errors, false)
            }
        } else if !trimmedInitialQuery.isEmpty {
            let baseForm: SearchForm = allowsAllSubjectTypes
                ? SearchForm(draftQuery: context.initialQuery)
                : SearchForm(
                    draftQuery: context.initialQuery,
                    applied: SearchCriteria(subjectType: .anime),
                    scope: .subjects(.anime),
                    title: resolvedTitle
                )
            let reduction = reduceSearchForm(baseForm, intent: .searchSubmitted)
            if reduction.errors.isEmpty {
                return (reduction.form, [], reduction.form.isActive)
            } else {
                return (reduction.form, reduction.errors, reduction.form.isActive)
            }
        }
        if !allowsAllSubjectTypes {
            let fallbackForm = SearchForm(
                draftQuery: context.initialQuery,
                applied: SearchCriteria(subjectType: .anime),
                scope: .subjects(.anime),
                title: resolvedTitle
            )
            return (fallbackForm, [], true)
        }
        return (SearchForm(draftQuery: context.initialQuery), [], false)
    }

    private func criteriaForSort(_ sort: SearchSort) -> SearchCriteria {
        var copy = form.applied
        copy.sort = sort
        if case .valid(let normalized) = normalizeSearchCriteria(copy) {
            return normalized
        }
        return copy
    }

    private func subjectPager(for sort: SearchSort) -> Pager<SubjectBo, SubjectBo> {
        if let existing = subjectPagersBySort[sort] {
            return existing
        }
        let searchRepo = container.searchRepository
        let pager = Pager<SubjectBo, SubjectBo>(
            read: { [weak self] in
                self?.subjectResultsBySort[sort] ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.subjectResultsBySort[sort] ?? PagedList(isLoading: false)
                mutate(&copy)
                self.subjectResultsBySort[sort] = copy
            },
            idOf: { $0.id },
            fetchFirstShown: { [weak self] in
                guard let criteria = await self?.subjectCriteriaBySort[sort] else {
                    return .success(PagedResult(items: [], total: 0, nextOffset: nil))
                }
                return try await searchRepo.search(criteria: criteria, offset: 0, reuseFirstPage: true)
            },
            fetchPage: { [weak self] offset in
                guard let criteria = await self?.subjectCriteriaBySort[sort] else {
                    return .success(PagedResult(items: [], total: 0, nextOffset: nil))
                }
                return try await searchRepo.search(criteria: criteria, offset: offset, reuseFirstPage: false)
            }
        )
        subjectPagersBySort[sort] = pager
        return pager
    }

    private func clearAllSubjectPagers() {
        for pager in subjectPagersBySort.values {
            pager.clear()
        }
        subjectPagersBySort.removeAll()
        subjectCriteriaBySort.removeAll()
        subjectResultsBySort.removeAll()
        activeSubjectBaseKey = nil
    }

    private func clearSubjectPagers(except keepSort: SearchSort) {
        for (sort, pager) in subjectPagersBySort where sort != keepSort {
            pager.clear()
        }
        subjectPagersBySort = subjectPagersBySort.filter { $0.key == keepSort }
        subjectCriteriaBySort = subjectCriteriaBySort.filter { $0.key == keepSort }
        subjectResultsBySort = subjectResultsBySort.filter { $0.key == keepSort }
    }

    private func ensureMonoPagersConfigured() {
        guard characterPager == nil else { return }
        let searchRepo = container.searchRepository

        characterPager = Pager<RelatedCharacterBo, RelatedCharacterBo>(
            read: { [weak self] in self?.characterResults ?? PagedList(isLoading: false) },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.characterResults
                mutate(&copy)
                self.characterResults = copy
            },
            idOf: { $0.id },
            fetchPage: { [weak self] offset in
                let keyword = (await self?.form.applied.query) ?? ""
                return try await searchRepo.searchCharacters(keyword: keyword, offset: offset)
            }
        )

        personPager = Pager<RelatedPersonBo, RelatedPersonBo>(
            read: { [weak self] in self?.personResults ?? PagedList(isLoading: false) },
            write: { [weak self] mutate in
                guard let self else { return }
                var copy = self.personResults
                mutate(&copy)
                self.personResults = copy
            },
            idOf: { $0.id },
            fetchPage: { [weak self] offset in
                let keyword = (await self?.form.applied.query) ?? ""
                return try await searchRepo.searchPersons(keyword: keyword, offset: offset)
            }
        )
    }

    private func dispatch(_ intent: SearchIntent) {
        let reduction = reduceSearchForm(form, intent: intent)
        let isSortNavigation: Bool = if case .sortChanged = intent { true } else { false }
        applyReduction(reduction, isSortNavigation: isSortNavigation)
    }

    private func applyReduction(_ reduction: SearchReduction, isSortNavigation: Bool = false) {
        if !reduction.errors.isEmpty {
            form = reduction.form
            validationErrors = reduction.errors
            syncExploreLayoutObservation()
            return
        }

        if !reduction.submit {
            form = reduction.form
            validationErrors = []
            syncExploreLayoutObservation()
            return
        }

        submit(
            reduction.form,
            writeHistory: reduction.writeHistory,
            isSortNavigation: isSortNavigation
        )
    }

    private func submit(
        _ nextForm: SearchForm,
        writeHistory: Bool,
        isSortNavigation: Bool = false
    ) {
        let nextBaseKey = SubjectBaseQueryKey(form: nextForm)
        let sameBaseQuery = nextForm.isActive
            && !nextForm.scope.isMono
            && activeSubjectBaseKey == nextBaseKey
        let activeSort = nextForm.applied.effectiveSort
        let existingSlot = subjectResultsBySort[activeSort]
        let sortSlotAction = SearchPresentation.resolveSubjectSortSlotAction(
            isSortNavigation: isSortNavigation,
            sameBaseQuery: sameBaseQuery,
            hasExistingPagerForSort: subjectPagersBySort[activeSort] != nil,
            sameCriteriaForSort: subjectCriteriaBySort[activeSort] == nextForm.applied,
            isSlotLoading: existingSlot?.isLoading ?? false,
            hasSlotError: existingSlot?.error != nil,
            hasSlotItemsOrConfirmedEmpty: existingSlot.map { !$0.items.isEmpty || $0.isConfirmedEmpty } ?? false
        )
        let preservesSortPagerStage = sortSlotAction == .reuseCachedSlot
            || sortSlotAction == .loadSortSlotKeepingSiblings

        form = nextForm
        validationErrors = []
        pendingInitialGlobalSubmit = false
        if !preservesSortPagerStage {
            searchGeneration &+= 1
        }
        syncExploreLayoutObservation()

        #if DEBUG
        if isPreviewMode { return }
        #endif

        ensureMonoPagersConfigured()

        guard nextForm.isActive else {
            clearAllSubjectPagers()
            characterPager?.clear()
            personPager?.clear()
            return
        }

        let trimmedQuery = nextForm.applied.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if writeHistory && !trimmedQuery.isEmpty {
            recordRecentSearch(trimmedQuery)
        }

        switch nextForm.scope {
        case .subjects:
            characterPager?.clear()
            personPager?.clear()
            switch sortSlotAction {
            case .reuseCachedSlot:
                break
            case .loadSortSlotKeepingSiblings:
                subjectCriteriaBySort[activeSort] = nextForm.applied
                subjectPager(for: activeSort).show(nextForm.applied)
            case .refreshActiveSlotClearingSiblings:
                clearSubjectPagers(except: activeSort)
                activeSubjectBaseKey = nextBaseKey
                subjectCriteriaBySort[activeSort] = nextForm.applied
                subjectPager(for: activeSort).show(nextForm.applied)
            case .resetAllSlotsAndLoad:
                clearAllSubjectPagers()
                activeSubjectBaseKey = nextBaseKey
                subjectCriteriaBySort[activeSort] = nextForm.applied
                subjectPager(for: activeSort).show(nextForm.applied)
            }

        case .character:
            clearAllSubjectPagers()
            personPager?.clear()
            characterPager?.show(trimmedQuery)

        case .person:
            clearAllSubjectPagers()
            characterPager?.clear()
            personPager?.show(trimmedQuery)
        }
    }

    private func reloadRecentSearches() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let searchRepo = container.searchRepository
        Task { [weak self] in
            guard let outcome = try? await searchRepo.recentSearches() else { return }
            switch outcome {
            case .success(let items):
                self?.recentSearches = items
            case .failed(let failure):
                self?.container.failureNotices.post(failure: failure)
            }
        }
    }

    private func recordRecentSearch(_ query: String) {
        let searchRepo = container.searchRepository
        Task { [weak self] in
            guard let outcome = try? await searchRepo.recordSearch(query) else { return }
            switch outcome {
            case .success:
                self?.reloadRecentSearches()
            case .failed(let failure):
                self?.container.failureNotices.post(failure: failure)
            }
        }
    }

    private func refreshTagCatalogIfNeeded(for subjectType: SubjectType?, expectedRound: UInt64) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard let concrete = subjectType.concreteOrNil else { return }
        catalogRefreshTask?.cancel()
        let catalogRepo = container.tagCatalogRepository
        catalogRefreshTask = Task { [weak self] in
            guard let outcome = try? await catalogRepo.refreshIfNeeded(type: concrete) else { return }
            guard !Task.isCancelled, let self else { return }
            guard self.filterRound == expectedRound, self.form.filterDraft != nil else { return }
            if case .failed(let failure) = outcome {
                self.container.failureNotices.post(failure: failure)
            } else if !self.panelQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.scheduleCatalogSearch()
            }
        }
    }

    private func scheduleCatalogSearch() {
        catalogSearchTask?.cancel()
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let raw = panelQuery
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let concrete = form.applied.subjectType.concreteOrNil else {
            catalogSuggestions = []
            return
        }
        let catalogRepo = container.tagCatalogRepository
        catalogSearchTask = Task { [weak self] in
            guard let entries = try? await catalogRepo.search(type: concrete, keyword: trimmed) else { return }
            guard !Task.isCancelled, let self else { return }
            if self.panelQuery == raw && self.form.applied.subjectType.concreteOrNil == concrete {
                self.catalogSuggestions = entries
            }
        }
    }

    private func syncExploreLayoutObservation() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let targetType: SubjectType? = form.scope.isMono ? nil : form.applied.subjectType.concreteOrNil
        guard let targetType else {
            layoutObserverTask?.cancel()
            layoutObserverTask = nil
            observedLayoutSubjectType = nil
            currentExploreLayout = []
            return
        }

        if observedLayoutSubjectType == targetType, layoutObserverTask != nil {
            return
        }

        layoutObserverTask?.cancel()
        observedLayoutSubjectType = targetType
        currentExploreLayout = []
        let layoutRepo = container.exploreLayoutRepository

        layoutObserverTask = Task { [weak self] in
            let stream = await layoutRepo.layouts(for: targetType)
            for await layout in stream {
                guard !Task.isCancelled, let self else { break }
                guard self.observedLayoutSubjectType == targetType else { break }
                self.currentExploreLayout = layout
            }
        }
    }

    private func cancelAllTasks() {
        catalogSearchTask?.cancel()
        catalogSearchTask = nil
        catalogRefreshTask?.cancel()
        catalogRefreshTask = nil
        layoutObserverTask?.cancel()
        layoutObserverTask = nil
        marksObserverTask?.cancel()
        marksObserverTask = nil
    }

    // MARK: - 预览夹具工厂

    #if DEBUG
    static func makePreviewIdle(container: AppContainer) -> SearchViewModel {
        SearchViewModel(
            previewContainer: container,
            form: SearchForm(scope: .subjects(nil)),
            recentSearches: ["葬送的芙莉莲", "迷宫饭", "吹响吧！上低音号", "今敏"]
        )
    }

    static func makePreviewActiveResults(container: AppContainer) -> SearchViewModel {
        let schoolOption = searchDimensionOptionFor(type: .anime, metaTag: "校园")?.option
            ?? SearchDimensionOption(label: "校园")
        let criteria = SearchCriteria(
            subjectType: .anime,
            sort: .collects,
            filters: SearchFilters(dimensions: [.genre: [schoolOption]])
        )
        let samples: [SubjectBo] = [
            SubjectBo(id: 27364, type: .anime, name: "Hyouka", nameCn: "冰菓", date: "2012-04-22", ratingScore: 8.2, ratingRank: 152),
            SubjectBo(id: 1424, type: .anime, name: "K-ON!", nameCn: "轻音少女", date: "2009-04-02", ratingScore: 8.3, ratingRank: 101),
            SubjectBo(id: 464376, type: .anime, name: "Makeine", nameCn: "败犬女主太多了！", date: "2024-07-13", ratingScore: 8.0, ratingRank: 266),
            SubjectBo(id: 51, type: .anime, name: "CLANNAD", nameCn: "CLANNAD", date: "2007-10-04", ratingScore: 8.4, ratingRank: 74),
            SubjectBo(id: 9912, type: .anime, name: "Nichijou", nameCn: "日常", date: "2011-04-03", ratingScore: 8.5, ratingRank: 49),
            SubjectBo(id: 876, type: .anime, name: "Toradora!", nameCn: "龙与虎", date: "2008-10-01", ratingScore: 8.0, ratingRank: 254),
        ]
        let list = PagedList<SubjectBo>(items: samples, total: samples.count, isLoading: false)
        return SearchViewModel(
            previewContainer: container,
            form: SearchForm(applied: criteria, scope: .subjects(.anime), title: "校园与青春"),
            subjectResultsBySort: [.collects: list, .trends: list, .date: list],
            collectionMarks: CollectionMarks(types: [27364: .dropped, 1424: .doing])
        )
    }

    static func makePreviewPushedTagBrowse(container: AppContainer) -> SearchViewModel {
        let criteria = SearchCriteria(
            subjectType: .anime,
            sort: .collects,
            filters: SearchFilters(tags: [.user("智斗")])
        )
        let samples: [SubjectBo] = [
            SubjectBo(id: 27364, type: .anime, name: "Hyouka", nameCn: "冰菓", date: "2012-04-22", ratingScore: 8.2, ratingRank: 152),
            SubjectBo(id: 1424, type: .anime, name: "K-ON!", nameCn: "轻音少女", date: "2009-04-02", ratingScore: 8.3, ratingRank: 101),
            SubjectBo(id: 464376, type: .anime, name: "Makeine", nameCn: "败犬女主太多了！", date: "2024-07-13", ratingScore: 8.0, ratingRank: 266),
            SubjectBo(id: 51, type: .anime, name: "CLANNAD", nameCn: "CLANNAD", date: "2007-10-04", ratingScore: 8.4, ratingRank: 74),
            SubjectBo(id: 9912, type: .anime, name: "Nichijou", nameCn: "日常", date: "2011-04-03", ratingScore: 8.5, ratingRank: 49),
            SubjectBo(id: 876, type: .anime, name: "Toradora!", nameCn: "龙与虎", date: "2008-10-01", ratingScore: 8.0, ratingRank: 254),
        ]
        let list = PagedList<SubjectBo>(items: samples, total: samples.count, isLoading: false)
        return SearchViewModel(
            previewContainer: container,
            hostMode: .pushedBrowse,
            form: SearchForm(applied: criteria, scope: .subjects(.anime), title: "动画 智斗"),
            subjectResultsBySort: [.rank: list, .collects: list, .date: list, .title: list],
            collectionMarks: CollectionMarks(types: [27364: .doing, 1424: .done])
        )
    }

    static func makePreviewFilterSheet(container: AppContainer) -> SearchViewModel {
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")?.option
            ?? SearchDimensionOption(label: "TV")
        let draft = SearchFilters(
            dimensions: [.category: [tvOption]],
            tags: [.user("公路片")],
            airtime: SearchAirtime(startYear: 2023, endYear: 2023, month: 10)
        )
        return SearchViewModel(
            previewContainer: container,
            form: SearchForm(
                applied: SearchCriteria(subjectType: .anime),
                scope: .subjects(.anime),
                filterDraft: draft
            )
        )
    }
    #endif
}
