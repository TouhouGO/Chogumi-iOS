import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

// MARK: - 模块编辑草稿与撤回模型

/// 探索页模块编辑器草稿状态（作品模块 / 方块模块共用 `.sheet(item:)` 载体）。
enum ExploreShelfEditor: Identifiable, Equatable {
    case works(WorksDraft)
    case tiles(TilesDraft)

    struct WorksDraft: Equatable {
        let type: SubjectType
        let originalId: String?
        let isFixed: Bool
        let fixedTitle: ExploreTitle?
        var criteria: SearchCriteria
        var name: String
        var style: WorkShelfStyle
        var filterDraft: SearchFilters?
    }

    struct TilesDraft: Equatable {
        let type: SubjectType
        let originalId: String?
        let source: TileShelfSource
        var name: String
        var tileKeys: [String]
        var drawing: TileDrawing
    }

    var id: String {
        switch self {
        case .works(let draft):
            "works:\(draft.type.rawValue):\(draft.originalId ?? "new")"
        case .tiles(let draft):
            "tiles:\(draft.type.rawValue):\(draft.originalId ?? "new")"
        }
    }

    var subjectType: SubjectType {
        switch self {
        case .works(let draft): draft.type
        case .tiles(let draft): draft.type
        }
    }

    var isNew: Bool {
        switch self {
        case .works(let draft): draft.originalId == nil
        case .tiles(let draft): draft.originalId == nil
        }
    }
}

/// 滑动移除模块后用于底部「撤销」悬浮条回退的快照。
struct ExploreRemovedModuleUndo: Identifiable, Equatable {
    let id = UUID()
    let type: SubjectType
    let moduleId: String
    let title: String
    let previousLayout: [ShelfEntry]
}

/// 探索页零按钮模块整理、新增、编辑与持久化协调器（复刻安卓端 `ShelfArranger` 并接入 `SearchFilterSheetController`）。
@Observable
@MainActor
final class ExploreArranger: SearchFilterSheetController {
    let container: AppContainer

    private(set) var isActive = false
    var isAddSheetPresented = false
    var editor: ExploreShelfEditor?
    private(set) var isSaving = false
    private(set) var removedUndo: ExploreRemovedModuleUndo?

    // MARK: - 共享筛选面板（`SearchFilterSheetController`）状态

    var panelQuery: String = "" {
        didSet {
            guard oldValue != panelQuery else { return }
            catalogSuggestions = []
            scheduleCatalogSearch()
        }
    }
    private(set) var catalogSuggestions: [TagCatalogEntry] = []

    var isFilterSheetPresented: Bool {
        get {
            if case .works(let draft) = editor {
                return draft.filterDraft != nil
            }
            return false
        }
        set {
            if !newValue {
                closeFilters()
            }
        }
    }

    var filterSheetDraft: SearchFilters {
        if case .works(let draft) = editor {
            return draft.filterDraft ?? draft.criteria.filters
        }
        return SearchFilters()
    }

    var filterSheetSubjectType: SubjectType? {
        editor?.subjectType.concreteOrNil
    }

    var filterSheetAllowsSubjectTypeChange: Bool {
        false
    }

    @ObservationIgnored private var filterRound: UInt64 = 0
    @ObservationIgnored private var catalogSearchTask: Task<Void, Never>?
    @ObservationIgnored private var catalogRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var undoAutoDismissTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        catalogSearchTask?.cancel()
        catalogRefreshTask?.cancel()
        undoAutoDismissTask?.cancel()
    }

    // MARK: - 整理态开合

    func enter() {
        isActive = true
    }

    func exit() {
        isActive = false
        isAddSheetPresented = false
        editor = nil
        dismissUndoBanner()
    }

    func dismissUndoBanner() {
        undoAutoDismissTask?.cancel()
        undoAutoDismissTask = nil
        removedUndo = nil
    }

    // MARK: - 原生重排、滑删与撤销

    func move(
        type: SubjectType,
        visibleRows: [ExploreArrangeRow],
        fromOffsets source: IndexSet,
        toOffset destination: Int
    ) {
        dismissUndoBanner()
        var orderedIds = visibleRows.map(\.id)
        orderedIds.move(fromOffsets: source, toOffset: destination)
        let finalIds = orderedIds
        persist(type: type) { layout in
            layout.reordered(ids: finalIds)
        }
    }

    func remove(
        type: SubjectType,
        id: String,
        title: String,
        currentLayout: [ShelfEntry]
    ) {
        let undo = ExploreRemovedModuleUndo(
            type: type,
            moduleId: id,
            title: title,
            previousLayout: currentLayout
        )
        removedUndo = undo
        scheduleUndoAutoDismiss(id: undo.id)
        persist(type: type) { layout in
            layout.withHidden(id)
        }
    }

    func undoLastRemove() {
        guard let undo = removedUndo else { return }
        dismissUndoBanner()
        let restored = undo.previousLayout
        persist(type: undo.type) { _ in restored }
    }

    // MARK: - 添加与恢复默认

    func openAddSheet() {
        dismissUndoBanner()
        isAddSheetPresented = true
    }

    func toggleChoice(type: SubjectType, choice: ShelfChoice) {
        let entry = choice.entry
        let hide = choice.shown
        persist(type: type) { layout in
            hide ? layout.withHidden(entry.id) : layout.withShown(entry)
        }
    }

    func resetDefaultLayout(type: SubjectType) {
        dismissUndoBanner()
        let layoutRepo = container.exploreLayoutRepository
        Task { [weak self] in
            do {
                try await layoutRepo.reset(type: type)
            } catch is CancellationError {
                return
            } catch {
                if let failure = try? classifyStorageFailure(error) {
                    self?.container.failureNotices.post(failure: failure)
                }
            }
        }
    }

    // MARK: - 模块编辑草稿（新建与修改）

    func openEditor(type: SubjectType, entry: ShelfEntry, today: BangumiSite.CalendarDay) {
        dismissUndoBanner()
        switch entry {
        case .works(let workEntry):
            switch workEntry.source {
            case .fixed:
                let title = shelfTitleOf(type: type, today: today, entry: entry)
                editor = .works(
                    ExploreShelfEditor.WorksDraft(
                        type: type,
                        originalId: workEntry.id,
                        isFixed: true,
                        fixedTitle: title,
                        criteria: SearchCriteria(subjectType: type),
                        name: title?.displayTitle ?? "",
                        style: workEntry.style,
                        filterDraft: nil
                    )
                )
            case .preset, .custom:
                guard let words = workEntry.source.words(for: type) else { return }
                editor = .works(
                    ExploreShelfEditor.WorksDraft(
                        type: type,
                        originalId: workEntry.id,
                        isFixed: false,
                        fixedTitle: nil,
                        criteria: words.criteria,
                        name: words.name,
                        style: workEntry.style,
                        filterDraft: nil
                    )
                )
            }

        case .tiles(let tileEntry):
            let currentKeys = tileEntry.tileKeys ?? defaultTileKeys(type: type, source: tileEntry.source)
            let name: String = switch tileEntry.source {
            case .fixed(let tileSet): tileSet.title(for: type).displayTitle
            case .custom(let customName): customName
            }
            editor = .tiles(
                ExploreShelfEditor.TilesDraft(
                    type: type,
                    originalId: tileEntry.id,
                    source: tileEntry.source,
                    name: name,
                    tileKeys: currentKeys,
                    drawing: tileEntry.drawing
                )
            )
        }
    }

    func newWorksModule(type: SubjectType) {
        isAddSheetPresented = false
        editor = .works(
            ExploreShelfEditor.WorksDraft(
                type: type,
                originalId: nil,
                isFixed: false,
                fixedTitle: nil,
                criteria: SearchCriteria(subjectType: type, sort: .collects),
                name: "",
                style: .posterRow,
                filterDraft: nil
            )
        )
    }

    func newTilesModule(type: SubjectType) {
        isAddSheetPresented = false
        editor = .tiles(
            ExploreShelfEditor.TilesDraft(
                type: type,
                originalId: nil,
                source: .custom(name: ""),
                name: "",
                tileKeys: [],
                drawing: .cascadeWide
            )
        )
    }

    func dismissEditor() {
        closeFilters()
        editor = nil
    }

    // MARK: - 作品模块草稿变更

    func updateWorksName(_ name: String) {
        guard case .works(var draft) = editor, !draft.isFixed else { return }
        draft.name = name
        editor = .works(draft)
    }

    func updateWorksStyle(_ style: WorkShelfStyle) {
        guard case .works(var draft) = editor else { return }
        draft.style = style
        editor = .works(draft)
    }

    func updateWorksSort(_ sort: SearchSort) {
        guard case .works(var draft) = editor, !draft.isFixed else { return }
        draft.criteria.sort = sort
        editor = .works(draft)
    }

    func removeWorksCondition(_ condition: ActiveCondition) {
        guard case .works(var draft) = editor, !draft.isFixed else { return }
        switch condition {
        case .dimension(let dimension, let option):
            draft.criteria = draft.criteria.toggleDimension(dimension, option: option)
        case .tag(let tag):
            draft.criteria.filters.tags.removeAll { $0 == tag }
        case .time:
            draft.criteria.filters.airtime = nil
        }
        editor = .works(draft)
    }

    func openWorksFilters() {
        guard case .works(var draft) = editor, !draft.isFixed else { return }
        draft.filterDraft = draft.criteria.filters
        editor = .works(draft)
        panelQuery = ""
        catalogSuggestions = []
        filterRound &+= 1
        refreshTagCatalogIfNeeded(for: draft.type, expectedRound: filterRound)
    }

    private func closeFilters() {
        guard case .works(var draft) = editor else { return }
        draft.filterDraft = nil
        editor = .works(draft)
        panelQuery = ""
        catalogSuggestions = []
    }

    // MARK: - 方块模块草稿变更

    func updateTilesName(_ name: String) {
        guard case .tiles(var draft) = editor, case .custom = draft.source else { return }
        draft.name = name
        editor = .tiles(draft)
    }

    func updateTilesDrawing(_ drawing: TileDrawing) {
        guard case .tiles(var draft) = editor else { return }
        draft.drawing = drawing
        editor = .tiles(draft)
    }

    func toggleTileKey(_ key: String) {
        guard case .tiles(var draft) = editor else { return }
        if let index = draft.tileKeys.firstIndex(of: key) {
            draft.tileKeys.remove(at: index)
        } else {
            draft.tileKeys.append(key)
        }
        editor = .tiles(draft)
    }

    func removeTileKey(_ key: String) {
        guard case .tiles(var draft) = editor else { return }
        draft.tileKeys.removeAll { $0 == key }
        editor = .tiles(draft)
    }

    // MARK: - 保存与移除编辑中模块

    var canSaveEditor: Bool {
        guard !isSaving, let editor else { return false }
        switch editor {
        case .works(let draft):
            return draft.isFixed || draft.criteria.filters.hasAdditionalFilters
        case .tiles(let draft):
            return !draft.tileKeys.isEmpty
        }
    }

    func saveEditor() {
        guard canSaveEditor, let snapshot = editor else { return }
        isSaving = true
        let layoutRepo = container.exploreLayoutRepository

        Task { [weak self] in
            defer { self?.isSaving = false }
            do {
                switch snapshot {
                case .works(let draft):
                    let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = trimmed.isEmpty ? draft.criteria.defaultPinnedShelfTitle : trimmed
                    let normalized: SearchCriteria = if case .valid(let valid) = normalizeSearchCriteria(draft.criteria) {
                        valid
                    } else {
                        draft.criteria
                    }
                    try await layoutRepo.edit(type: draft.type) { layout in
                        layout.withWorkShelfSaved(
                            type: draft.type,
                            originalId: draft.originalId,
                            criteria: normalized,
                            name: finalName,
                            style: draft.style
                        )
                    }

                case .tiles(let draft):
                    let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let resolvedTiles = tilesOf(type: draft.type, source: draft.source, keys: draft.tileKeys)
                    let fallbackName = combinationTitle(resolvedTiles.map(\.label.displayTitle)).displayTitle
                    let finalName = trimmed.isEmpty ? fallbackName : trimmed
                    try await layoutRepo.edit(type: draft.type) { layout in
                        layout.withTileShelfSaved(
                            type: draft.type,
                            originalId: draft.originalId,
                            name: finalName,
                            tileKeys: draft.tileKeys,
                            drawing: draft.drawing
                        )
                    }
                }
                self?.dismissEditor()
            } catch is CancellationError {
                return
            } catch {
                if let failure = try? classifyStorageFailure(error) {
                    self?.container.failureNotices.post(failure: failure)
                }
            }
        }
    }

    func removeEditedModule(currentLayout: [ShelfEntry]) {
        guard let editor else { return }
        switch editor {
        case .works(let draft):
            guard let id = draft.originalId else { return }
            let title = draft.isFixed
                ? (draft.fixedTitle?.displayTitle ?? draft.name)
                : (draft.name.isEmpty ? draft.criteria.defaultPinnedShelfTitle : draft.name)
            dismissEditor()
            remove(type: draft.type, id: id, title: title, currentLayout: currentLayout)

        case .tiles(let draft):
            guard let id = draft.originalId else { return }
            let title = draft.name
            dismissEditor()
            remove(type: draft.type, id: id, title: title, currentLayout: currentLayout)
        }
    }

    // MARK: - SearchFilterSheetController 转发（唯一复用 `SearchFilterSheetView`）

    func onDraftCleared() {
        mutateFilterDraft { _ in SearchFilters() }
    }

    func onFiltersSaved() {
        guard case .works(var draft) = editor, let activeDraft = draft.filterDraft else { return }
        var updated = draft.criteria
        updated.filters = activeDraft
        if case .valid(let normalized) = normalizeSearchCriteria(updated) {
            updated = normalized
        }
        draft.criteria = updated
        draft.filterDraft = nil
        editor = .works(draft)
        panelQuery = ""
        catalogSuggestions = []
    }

    func onFilterSheetSubjectTypeSelected(_ type: SubjectType?) {
        _ = type
    }

    func onDraftTagRemoved(_ tag: TagFilter) {
        mutateFilterDraft { filters in
            var copy = filters
            copy.tags.removeAll { $0 == tag }
            return copy
        }
    }

    func onDraftWordPicked(_ word: String, pick: WordPick) {
        guard case .works(let draft) = editor else { return }
        mutateFilterDraft { filters in
            let temp = SearchCriteria(subjectType: draft.type, filters: filters)
            return temp.pickWord(word, pick: pick).filters
        }
    }

    func onDraftDimensionToggled(_ dimension: SearchDimension, option: SearchDimensionOption) {
        guard case .works(let draft) = editor else { return }
        mutateFilterDraft { filters in
            let temp = SearchCriteria(subjectType: draft.type, filters: filters)
            return temp.toggleDimension(dimension, option: option).filters
        }
    }

    func onDraftAirtimeChanged(_ airtime: SearchAirtime?) {
        mutateFilterDraft { filters in
            var copy = filters
            copy.airtime = airtime
            return copy
        }
    }

    // MARK: - 内部实现

    private func mutateFilterDraft(_ transform: (SearchFilters) -> SearchFilters) {
        guard case .works(var draft) = editor else { return }
        let base = draft.filterDraft ?? draft.criteria.filters
        draft.filterDraft = transform(base)
        editor = .works(draft)
    }

    private func persist(
        type: SubjectType,
        change: @escaping @Sendable ([ShelfEntry]) -> [ShelfEntry]
    ) {
        let layoutRepo = container.exploreLayoutRepository
        Task { [weak self] in
            do {
                try await layoutRepo.edit(type: type, change)
            } catch is CancellationError {
                return
            } catch {
                if let failure = try? classifyStorageFailure(error) {
                    self?.container.failureNotices.post(failure: failure)
                }
            }
        }
    }

    private func scheduleUndoAutoDismiss(id: UUID) {
        undoAutoDismissTask?.cancel()
        undoAutoDismissTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
            guard !Task.isCancelled, self?.removedUndo?.id == id else { return }
            self?.removedUndo = nil
        }
    }

    private func refreshTagCatalogIfNeeded(for subjectType: SubjectType, expectedRound: UInt64) {
        guard let concrete = subjectType.concreteOrNil else { return }
        catalogRefreshTask?.cancel()
        let catalogRepo = container.tagCatalogRepository
        catalogRefreshTask = Task { [weak self] in
            guard let outcome = try? await catalogRepo.refreshIfNeeded(type: concrete) else { return }
            guard !Task.isCancelled, let self, self.filterRound == expectedRound else { return }
            if case .failed(let failure) = outcome {
                self.container.failureNotices.post(failure: failure)
            } else if !self.panelQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.scheduleCatalogSearch()
            }
        }
    }

    private func scheduleCatalogSearch() {
        catalogSearchTask?.cancel()
        let raw = panelQuery
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let concrete = filterSheetSubjectType else {
            catalogSuggestions = []
            return
        }
        let catalogRepo = container.tagCatalogRepository
        catalogSearchTask = Task { [weak self] in
            guard let entries = try? await catalogRepo.search(type: concrete, keyword: trimmed) else { return }
            guard !Task.isCancelled, let self else { return }
            if self.panelQuery == raw && self.filterSheetSubjectType == concrete {
                self.catalogSuggestions = entries
            }
        }
    }
}
