import Foundation

/// 搜索页表单状态：输入草稿 + 当前作用域 + 已提交条件 + 筛选面板草稿 + 一次性路由标题。
public struct SearchForm: Sendable, Equatable {
    public var draftQuery: String
    public var applied: SearchCriteria
    public var scope: SearchScope
    public var filterDraft: SearchFilters?
    public var title: String?

    public init(
        draftQuery: String = "",
        applied: SearchCriteria = SearchCriteria(),
        scope: SearchScope? = nil,
        filterDraft: SearchFilters? = nil,
        title: String? = nil
    ) {
        self.draftQuery = draftQuery
        self.applied = applied
        self.scope = scope ?? .subjects(applied.subjectType)
        self.filterDraft = filterDraft
        self.title = title
    }

    public var isActive: Bool {
        switch scope {
        case .subjects:
            applied.isActive
        case .character, .person:
            !applied.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

public enum SearchIntent: Sendable, Equatable {
    case queryChanged(String)
    case searchSubmitted
    case queryCleared
    case scopeChanged(SearchScope)
    case sortChanged(SearchSort)
    case filtersOpened
    case filtersDismissed
    case draftTagRemoved(TagFilter)
    case draftWordPicked(String, WordPick)
    case draftDimensionToggled(SearchDimension, SearchDimensionOption)
    case draftAirtimeChanged(SearchAirtime?)
    case draftCleared
    case filtersSaved
    case historyClicked(String)
}

public struct SearchReduction: Sendable, Equatable {
    public let form: SearchForm
    public let submit: Bool
    public let writeHistory: Bool
    public let errors: [SearchValidationError]

    public init(
        form: SearchForm,
        submit: Bool = false,
        writeHistory: Bool = false,
        errors: [SearchValidationError] = []
    ) {
        self.form = form
        self.submit = submit
        self.writeHistory = writeHistory
        self.errors = errors
    }
}

/// 纯函数表单状态归约：草稿事件与已提交条件严格隔离，规范化校验与标题作废在此唯一裁决。
public func reduceSearchForm(_ form: SearchForm, intent: SearchIntent) -> SearchReduction {
    if let draftUpdated = reduceDraft(form, intent: intent) {
        return SearchReduction(form: draftUpdated)
    }

    let old = form.applied
    var nextScope = form.scope
    var draftQuery = form.draftQuery
    var candidate: SearchCriteria

    switch intent {
    case .searchSubmitted:
        candidate = old
        candidate.query = form.draftQuery.trimmingCharacters(in: .whitespacesAndNewlines)

    case .queryCleared:
        candidate = old
        candidate.query = ""
        draftQuery = ""

    case .scopeChanged(let target):
        guard target != form.scope else {
            return SearchReduction(form: form)
        }
        nextScope = target
        switch target {
        case .subjects(let type):
            candidate = old.withSubjectType(type)
        case .character, .person:
            candidate = old
        }

    case .sortChanged(let sort):
        if form.scope.isMono {
            return SearchReduction(form: form)
        }
        candidate = old
        candidate.sort = sort

    case .filtersSaved:
        if form.scope.isMono {
            var cleared = form
            cleared.filterDraft = nil
            return SearchReduction(form: cleared)
        }
        guard let panelDraft = form.filterDraft else {
            return SearchReduction(form: form)
        }
        candidate = old
        candidate.filters = panelDraft

    case .historyClicked(let keyword):
        candidate = old
        candidate.query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        draftQuery = keyword

    case .queryChanged,
         .filtersOpened,
         .filtersDismissed,
         .draftTagRemoved,
         .draftWordPicked,
         .draftDimensionToggled,
         .draftAirtimeChanged,
         .draftCleared:
        return SearchReduction(form: form)
    }

    let normalized: SearchCriteria
    switch normalizeSearchCriteria(candidate) {
    case .invalid(let errors):
        var kept = form
        if case .filtersSaved = intent {
            kept.filterDraft = nil
        }
        return SearchReduction(form: kept, errors: errors)
    case .valid(let valid):
        normalized = valid
    }

    let changed = normalized != old || nextScope != form.scope
    let submit: Bool = switch intent {
    case .searchSubmitted, .historyClicked: true
    default: changed
    }
    let writeHistory: Bool
    if case .searchSubmitted = intent,
       !normalized.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        writeHistory = true
    } else {
        writeHistory = false
    }

    let nextFilterDraft: SearchFilters? = if case .filtersSaved = intent {
        nil
    } else if nextScope.isMono {
        nil
    } else {
        form.filterDraft
    }

    return SearchReduction(
        form: SearchForm(
            draftQuery: draftQuery,
            applied: normalized,
            scope: nextScope,
            filterDraft: nextFilterDraft,
            title: changed ? nil : form.title
        ),
        submit: submit,
        writeHistory: writeHistory
    )
}

private func reduceDraft(_ form: SearchForm, intent: SearchIntent) -> SearchForm? {
    var next = form
    switch intent {
    case .queryChanged(let value):
        next.draftQuery = value
        return next

    case .filtersOpened:
        if !form.scope.isMono {
            next.filterDraft = form.applied.filters
        }
        return next

    case .filtersDismissed:
        next.filterDraft = nil
        return next

    case .draftTagRemoved(let tag):
        guard var draft = form.filterDraft else { return form }
        draft.tags.removeAll { $0 == tag }
        next.filterDraft = draft
        return next

    case .draftWordPicked(let word, let pick):
        guard let draft = form.filterDraft else { return form }
        var temp = form.applied
        temp.filters = draft
        next.filterDraft = temp.pickWord(word, pick: pick).filters
        return next

    case .draftDimensionToggled(let dimension, let option):
        guard let draft = form.filterDraft else { return form }
        var temp = form.applied
        temp.filters = draft
        next.filterDraft = temp.toggleDimension(dimension, option: option).filters
        return next

    case .draftAirtimeChanged(let airtime):
        guard var draft = form.filterDraft else { return form }
        draft.airtime = airtime
        next.filterDraft = draft
        return next

    case .draftCleared:
        guard form.filterDraft != nil else { return form }
        next.filterDraft = SearchFilters()
        return next

    default:
        return nil
    }
}

/// 筛选面板建议条目。
public enum FilterSuggestion: Sendable, Equatable, Hashable {
    case dimension(SearchDimension, label: String)
    case word(label: String)
    case catalog(label: String, count: Int)

    public var label: String {
        switch self {
        case .dimension(_, let label), .word(let label), .catalog(let label, _):
            label
        }
    }
}

public let filterSuggestionLimit = 8

/// 筛选面板输入建议合成：1) 词典维度取值 2) 非维度题材词 3) 目录高频词（跳过维度词与重名）4) 至多 8 条后追加自由词兜底。
public func filterSuggestions(
    subjectType: SubjectType?,
    raw: String,
    catalog: [TagCatalogEntry] = []
) -> [FilterSuggestion]? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }

    var rows: [FilterSuggestion] = []
    var seenLabels = Set<String>()

    for group in searchDimensionsFor(subjectType) {
        for option in group.options where option.label.localizedCaseInsensitiveContains(text) {
            rows.append(.dimension(group.dimension, label: option.label))
            seenLabels.insert(option.label)
        }
    }

    for word in themeWordsFor(subjectType) where word.localizedCaseInsensitiveContains(text) {
        if case .userTag = resolveTagInput(type: subjectType, text: word) {
            rows.append(.word(label: word))
            seenLabels.insert(word)
        }
    }

    for entry in catalog {
        guard !seenLabels.contains(entry.name) else { continue }
        if case .dimension = resolveTagInput(type: subjectType, text: entry.name) {
            continue
        }
        rows.append(.catalog(label: entry.name, count: entry.count))
        seenLabels.insert(entry.name)
    }

    let hasExactMatch = rows.contains { $0.label.caseInsensitiveCompare(text) == .orderedSame }
    var out = Array(rows.prefix(filterSuggestionLimit))
    if !hasExactMatch {
        out.append(.word(label: text))
    }
    return out
}
