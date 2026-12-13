import ChogumiData
import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 收藏编辑目标

/// 唤起共享收藏编辑半屏弹窗所需的最小目标标识。
struct CollectionEditTarget: Identifiable, Equatable, Sendable {
    let id: Int
    let fallbackSubject: SubjectBo?
    let transitionSourceID: ChogumiTransitionSourceID?

    init(
        id: Int,
        fallbackSubject: SubjectBo? = nil,
        transitionSourceID: ChogumiTransitionSourceID? = nil
    ) {
        self.id = id
        self.fallbackSubject = fallbackSubject
        self.transitionSourceID = transitionSourceID
    }
}

// MARK: - 收藏编辑半屏弹窗状态模型

private enum CollectionEditSheetMetrics {
    static let barTrackSpacing: CGFloat = 6
    static let tapToggleDistanceLimit: CGFloat = 6
    static let stepperCountWidth: CGFloat = 76
    static let commentLineRange = 2...4
    static let tagSuggestionsLimit: Int = 24
    static let tagTokenMinHeight: CGFloat = ChogumiSpacing.xxl
}

/// 共享收藏编辑半屏弹窗模型：负责拉取收藏、条目、常用标签与正片进度，维护草稿并在保存或移除失败时于当前面板提示。
@Observable
@MainActor
final class CollectionEditSheetModel {
    let subjectId: Int
    let container: AppContainer
    let notices = FailureNoticeCenter()
    private let ownerId: Int?
    var currentSession: AccountSession? {
        guard let ownerId, let session = container.accountSession, session.isAuthenticated,
              session.userId == ownerId else { return nil }
        return session
    }

    private(set) var draft: CollectionEditDraftState
    private(set) var tagDraft: CollectionTagEditorState
    private(set) var subjectLoad: Load<SubjectBo>
    private(set) var subject: SubjectBo?
    private(set) var mainEpisodes: [EpisodeBo] = []
    private(set) var episodesFailure: Failure?
    private(set) var popularTagSuggestions: [CollectionTagSuggestion] = []
    private(set) var personalTagSuggestions: [CollectionTagSuggestion] = []
    var preferredTagSuggestionSource: CollectionTagSuggestionSource = .popular

    var selectedType: CollectionType {
        get { draft.selectedType }
        set { draft.setSelectedType(newValue) }
    }

    var score: Int {
        get { draft.score }
        set { draft.setScore(newValue) }
    }

    var episodeIndex: Int {
        get { draft.episodeIndex }
        set { draft.setEpisodeIndex(newValue) }
    }

    var bookEpStatus: Int {
        get { draft.bookEpStatus }
        set { draft.setBookEpStatus(newValue) }
    }

    var bookVolStatus: Int {
        get { draft.bookVolStatus }
        set { draft.setBookVolStatus(newValue) }
    }

    var tagInput: String {
        get { tagDraft.inputText }
        set { tagDraft.updateInputText(newValue) }
    }

    var comment: String {
        get { draft.comment }
        set { draft.setComment(newValue) }
    }

    var isPrivate: Bool {
        get { draft.isPrivate }
        set { draft.setIsPrivate(newValue) }
    }

    var isUncollectConfirmationPresented = false
    private(set) var isSaving = false
    private(set) var isRemoving = false

    @ObservationIgnored private var episodeLoadTask: Task<Void, Never>?
    @ObservationIgnored private var personalTagsTask: Task<Void, Never>?
    @ObservationIgnored private var personalTagsLoadedForType: SubjectType?
    #if DEBUG
    @ObservationIgnored private let isPreviewMode: Bool
    #endif

    init(subjectId: Int, fallbackSubject: SubjectBo?, container: AppContainer, openingSession: AccountSession) {
        self.ownerId = openingSession.userId
        self.subjectId = subjectId
        self.subject = fallbackSubject
        self.subjectLoad = fallbackSubject.map { .ready($0, fromCache: true) } ?? .pending
        self.draft = CollectionEditDraftState(
            hasSubjectBaseline: fallbackSubject != nil,
            collectionLoad: .pending
        )
        self.tagDraft = CollectionTagEditorState()
        self.popularTagSuggestions = CollectionTagEditorState.popularSuggestions(
            for: fallbackSubject,
            limit: CollectionEditSheetMetrics.tagSuggestionsLimit
        )
        self.container = container
        #if DEBUG
        self.isPreviewMode = false
        #endif
    }

    #if DEBUG
    /// 仅供 `#Preview` 使用的静态夹具构造器，避免无凭据预览卡在未登录或待加载态。
    init(
        previewSubject: SubjectBo,
        previewCollection: UserCollectionBo?,
        previewEpisodes: [EpisodeBo] = [],
        previewWatchStates: [Int: EpisodeStatus] = [:],
        previewPersonalTags: [CollectionTagSuggestion] = [],
        container: AppContainer
    ) {
        self.ownerId = nil
        self.subjectId = previewSubject.id
        self.subject = previewSubject
        self.subjectLoad = .ready(previewSubject, fromCache: true)
        var seededDraft = CollectionEditDraftState(
            hasSubjectBaseline: true,
            collectionLoad: .ready(previewCollection, fromCache: true)
        )
        seededDraft.applyCollectionBaseline(previewCollection)
        seededDraft.applyEpisodeBaseline(episodes: previewEpisodes, watchStates: previewWatchStates)
        self.draft = seededDraft
        self.tagDraft = CollectionTagEditorState(baselineTags: previewCollection?.tags ?? [])
        self.popularTagSuggestions = CollectionTagEditorState.popularSuggestions(
            for: previewSubject,
            limit: CollectionEditSheetMetrics.tagSuggestionsLimit
        )
        self.personalTagSuggestions = previewPersonalTags
        self.mainEpisodes = EpisodeTracking.mainEpisodes(previewEpisodes)
        self.container = container
        self.isPreviewMode = true
    }
    #endif

    isolated deinit {
        episodeLoadTask?.cancel()
        personalTagsTask?.cancel()
    }

    var activeTagSuggestionSource: CollectionTagSuggestionSource? {
        CollectionTagEditorState.resolvedSuggestionSource(
            preferred: preferredTagSuggestionSource,
            popular: popularTagSuggestions,
            personal: personalTagSuggestions
        )
    }

    var showsTagSuggestionSourcePicker: Bool {
        !popularTagSuggestions.isEmpty && !personalTagSuggestions.isEmpty
    }

    var displayedTagSuggestions: [CollectionTagSuggestion] {
        switch activeTagSuggestionSource {
        case .popular: popularTagSuggestions
        case .personal: personalTagSuggestions
        case nil: []
        }
    }

    func commitTagInput() {
        _ = tagDraft.commitInput()
    }

    func toggleSuggestedTag(_ name: String) {
        tagDraft.toggleSuggestion(name)
    }

    func removeTag(_ tag: String) {
        tagDraft.removeTag(tag)
    }

    var collectionLoad: Load<UserCollectionBo?> {
        draft.collectionLoad
    }

    var existingCollection: UserCollectionBo? {
        draft.existingCollection
    }

    var hasBaseline: Bool {
        draft.hasBaseline
    }

    var hasLoadedEpisodeBaseline: Bool {
        draft.hasLoadedEpisodeBaseline
    }

    var activeLoadFailure: Failure? {
        guard !hasBaseline else { return nil }
        return draft.collectionLoad.failureOrNil ?? subjectLoad.failureOrNil
    }

    var resolvedSubjectType: SubjectType {
        subject?.type.concreteOrNil
            ?? existingCollection?.subjectType.concreteOrNil
            ?? .anime
    }

    var progressUnit: ProgressUnit? {
        subjectTypeSpec(resolvedSubjectType).progressUnit
    }

    var displayTitle: String {
        if let name = subject?.displayName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return "作品 #\(String(subjectId))"
    }

    var headerMetaParts: [String] {
        var parts: [String] = []
        let type = resolvedSubjectType
        if type != .unknown {
            parts.append(type.displayName)
        }
        if let date = subject?.date, let ym = parseSubjectYearMonth(date) {
            parts.append("\(String(ym.year)) 年")
        }
        let showPublicRatings = container.resolvedFeatures.publicRatings
        if showPublicRatings, let rating = subject?.ratingScore, rating > 0 {
            parts.append("公共 ★ \(String(format: "%.1f", rating))")
        }
        return parts
    }

    var isBusy: Bool {
        isSaving || isRemoving
    }

    var canSave: Bool {
        draft.canSave(isBusy: isBusy)
    }

    var canUncollect: Bool {
        hasBaseline && existingCollection != nil
    }

    var maxBookChapters: Int? {
        guard let eps = subject?.eps, eps > 0 else { return nil }
        return eps
    }

    var maxBookVolumes: Int? {
        guard let vols = subject?.volumes, vols > 0 else { return nil }
        return vols
    }

    /// 并行加载单条收藏、条目基础资料（含大家常用标签）、我的常用标签与正片进度。
    func load() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard let session = currentSession else { return }
        episodeLoadTask?.cancel()
        episodeLoadTask = nil
        personalTagsTask?.cancel()
        personalTagsTask = nil
        personalTagsLoadedForType = nil
        let shouldFetchSubject = subject == nil || subject?.hasFullDetail == false
        startPersonalTagsLoadIfReady()
        await withTaskCancellationHandler {
            async let collectionTask: Void = loadCollectionStream(for: session)
            async let subjectTask: Void = loadSubjectIfNeeded(shouldFetchSubject)
            _ = await (collectionTask, subjectTask)
            guard !Task.isCancelled else { return }
            startEpisodeLoadIfReady()
            startPersonalTagsLoadIfReady()
            await episodeLoadTask?.value
            await personalTagsTask?.value
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.currentSession == session else { return }
                self.episodeLoadTask?.cancel()
                self.personalTagsTask?.cancel()
            }
        }
    }

    private func loadSubjectIfNeeded(_ shouldFetch: Bool) async {
        guard shouldFetch else { return }
        await loadSubjectStream()
    }

    private func startEpisodeLoadIfReady() {
        guard draft.hasBaseline,
              progressUnit == .episode,
              episodeLoadTask == nil,
              !draft.hasLoadedEpisodeBaseline else {
            return
        }
        episodeLoadTask = Task { [weak self] in
            await self?.loadEpisodeProgress()
        }
    }

    private func startPersonalTagsLoadIfReady() {
        guard draft.hasSubjectBaseline || existingCollection != nil else { return }
        let targetType = resolvedSubjectType
        guard targetType != .unknown, personalTagsLoadedForType != targetType else { return }
        personalTagsLoadedForType = targetType
        personalTagsTask?.cancel()
        personalTagsTask = Task { [weak self] in
            await self?.loadPersonalTagSuggestions(for: targetType)
        }
    }

    /// 仅重试拉取正片列表与逐集观看状态。
    func retryEpisodes() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard progressUnit == .episode else { return }
        episodeLoadTask?.cancel()
        let task = Task<Void, Never> { [weak self] in
            await self?.loadEpisodeProgress()
        }
        episodeLoadTask = task
        await task.value
    }

    /// 提交当前收藏与进度改动；成功返回 `true`（关闭面板），失败保留面板与草稿并在面板内提示。
    func save(for session: AccountSession) async -> Bool {
        guard canSave, currentSession == session else { return false }
        guard tagDraft.commitInput() else { return false }
        isSaving = true
        defer { isSaving = false }

        let resolvedType = resolvedSubjectType
        let isBook = EpisodeTracking.tracksCounts(resolvedType)
        let baseline = existingCollection
        let diff = CollectionTagEditorState.buildSaveDiff(
            baseline: baseline,
            selectedType: selectedType,
            score: score,
            isBook: isBook,
            bookEpStatus: bookEpStatus,
            bookVolStatus: bookVolStatus,
            comment: comment,
            isPrivate: isPrivate,
            tags: tagDraft.selectedTags
        )
        let episodeTarget = draft.episodeTarget(progressUnit: progressUnit, mainEpisodes: mainEpisodes)

        let store = container.collectionStore
        let orchestrator = container.progressOrchestrator
        let targetSubjectId = subjectId

        do {
            let outcome: Outcome<Void> = try await orchestrator.withSubjectLock(subjectId: targetSubjectId) {
                if !diff.isEmpty {
                    let collectionResult = try await store.updateCollection(
                        subjectId: targetSubjectId,
                        modify: diff,
                        subjectType: resolvedType,
                        expectedSession: session
                    )
                    if case .failed = collectionResult {
                        return collectionResult
                    }
                }
                if let episodeTarget {
                    return try await orchestrator.markWatchedUpTo(
                        subjectId: targetSubjectId,
                        target: episodeTarget,
                        session: session
                    )
                }
                return .success(())
            }

            guard currentSession == session else { return false }
            switch outcome {
            case .success:
                return true
            case .failed(let failure):
                if !diff.isEmpty,
                   let refreshed = try? await store.cachedCollection(subjectId: targetSubjectId, expectedSession: session) {
                    draft.committedCollectionOverride = refreshed
                    tagDraft.reconcileCommittedBaseline(refreshed.tags)
                }
                notices.post(failure: failure)
                return false
            }
        } catch is CancellationError {
            return false
        } catch {
            if let failure = try? classifyFailure(error) {
                notices.post(failure: failure)
            }
            return false
        }
    }

    /// 确认移除当前收藏；失败保留面板并在面板内提示，成功返回 `true`。
    func removeCollection(for session: AccountSession) async -> Bool {
        guard !isBusy, canUncollect, currentSession == session else { return false }
        isRemoving = true
        defer { isRemoving = false }

        let store = container.collectionStore
        let orchestrator = container.progressOrchestrator
        let targetSubjectId = subjectId

        do {
            let outcome: Outcome<Void> = try await orchestrator.withSubjectLock(subjectId: targetSubjectId) {
                try await store.removeCollection(subjectId: targetSubjectId, expectedSession: session)
            }
            guard currentSession == session else { return false }
            switch outcome {
            case .success:
                return true
            case .failed(let failure):
                notices.post(failure: failure)
                return false
            }
        } catch is CancellationError {
            return false
        } catch {
            if let failure = try? classifyFailure(error) {
                notices.post(failure: failure)
            }
            return false
        }
    }

    // MARK: 内部拉取辅助

    @discardableResult
    private func applySubject(_ incoming: SubjectBo, preferIncoming: Bool) -> Bool {
        guard CollectionTagEditorState.shouldReplaceSubject(
            current: subject,
            incoming: incoming,
            preferIncoming: preferIncoming
        ) else {
            return false
        }
        subject = incoming
        popularTagSuggestions = CollectionTagEditorState.popularSuggestions(
            for: incoming,
            limit: CollectionEditSheetMetrics.tagSuggestionsLimit
        )
        return true
    }

    private func loadCollectionStream(for session: AccountSession) async {
        draft.collectionLoad = draft.collectionLoad.advance(to: .pending)
        let stream = container.collectionStore.getCollection(subjectId: subjectId, expectedSession: session)
        for await next in stream {
            guard !Task.isCancelled else { return }
            guard currentSession == session else { return }
            if let hidden = draft.collectionLoad.hiddenFailure(of: next) {
                notices.post(failure: hidden)
            }
            draft.collectionLoad = draft.collectionLoad.advance(to: next)
            if case .ready(let collection, let fromCache) = next {
                if let hydratedSubject = collection?.subject {
                    let accepted = applySubject(hydratedSubject, preferIncoming: false)
                    if accepted || !draft.hasSubjectBaseline {
                        subjectLoad = subjectLoad.advance(to: .ready(hydratedSubject, fromCache: fromCache))
                        draft.hasSubjectBaseline = true
                    }
                }
                draft.applyCollectionBaseline(collection)
                tagDraft.applyBaseline(collection?.tags ?? [])
                if collection == nil, draft.hasLoadedEpisodeBaseline {
                    draft.applyEpisodeBaseline(episodes: mainEpisodes, watchStates: [:])
                }
                startEpisodeLoadIfReady()
                startPersonalTagsLoadIfReady()
            }
        }
    }

    private func loadSubjectStream() async {
        subjectLoad = subjectLoad.advance(to: .pending)
        let stream = container.subjectRepository.getSubject(id: subjectId, refresh: false)
        for await next in stream {
            guard !Task.isCancelled else { return }
            if let hidden = subjectLoad.hiddenFailure(of: next),
               hidden != .sessionChanged,
               hidden != .notLoggedIn {
                notices.post(failure: hidden)
            }
            subjectLoad = subjectLoad.advance(to: next)
            if case .ready(let fetched, _) = next {
                applySubject(fetched, preferIncoming: true)
                draft.hasSubjectBaseline = true
                startEpisodeLoadIfReady()
                startPersonalTagsLoadIfReady()
            }
        }
    }

    private func loadPersonalTagSuggestions(for targetType: SubjectType) async {
        guard let session = currentSession else { return }
        let collections = (try? await container.collectionStore.cachedUserCollections(
            subjectType: targetType,
            type: nil,
            expectedSession: session
        )) ?? []
        guard !Task.isCancelled, currentSession == session, resolvedSubjectType == targetType else { return }
        personalTagSuggestions = CollectionTagEditorState.personalSuggestions(
            from: collections,
            limit: CollectionEditSheetMetrics.tagSuggestionsLimit
        )
    }

    private func loadEpisodeProgress() async {
        guard let session = currentSession else { return }
        episodesFailure = nil
        var loadedEpisodes: [EpisodeBo]?
        let stream = container.subjectEpisodesRepository.getEpisodes(subjectId: subjectId, refresh: false)
        for await next in stream {
            guard currentSession == session, !Task.isCancelled else { return }
            switch next {
            case .pending:
                break
            case .ready(let episodes, _):
                loadedEpisodes = episodes
                mainEpisodes = EpisodeTracking.mainEpisodes(episodes)
                episodesFailure = nil
            case .failed(let failure):
                if loadedEpisodes == nil {
                    episodesFailure = failure
                } else if failure != .sessionChanged, failure != .notLoggedIn {
                    notices.post(failure: failure)
                }
            }
        }
        guard currentSession == session, !Task.isCancelled, let episodes = loadedEpisodes else { return }

        let mains = EpisodeTracking.mainEpisodes(episodes)
        mainEpisodes = mains
        if mains.isEmpty || existingCollection == nil {
            draft.applyEpisodeBaseline(episodes: episodes, watchStates: [:])
            episodesFailure = nil
            return
        }

        if let ledger = try? await container.watchStateStore.watchHistoryLedger(
            subjectIds: [subjectId],
            session: session
        ),
           ledger.current.contains(subjectId),
           let cachedStates = try? await container.watchStateStore.cachedWatchStates(
               subjectId: subjectId,
               expectedSession: session
           ), currentSession == session, !Task.isCancelled {
            draft.applyEpisodeBaseline(episodes: episodes, watchStates: cachedStates)
            episodesFailure = nil
        }

        do {
            let refreshed = try await container.watchStateStore.refreshEpisodeWatchStates(
                subjectId: subjectId,
                expectedSession: session
            )
            guard currentSession == session, !Task.isCancelled else { return }
            switch refreshed {
            case .success(let serverStates):
                draft.applyEpisodeBaseline(episodes: episodes, watchStates: serverStates)
                episodesFailure = nil
            case .failed(let failure):
                if draft.hasLoadedEpisodeBaseline {
                    if failure != .sessionChanged, failure != .notLoggedIn {
                        notices.post(failure: failure)
                    }
                } else {
                    episodesFailure = failure
                }
            }
        } catch {
            return
        }
    }
}

// MARK: - 收藏编辑半屏弹窗视图

/// 共享半屏收藏编辑与 10 星柱状滑动评分弹窗：
/// - 统一承载封面/标题/元信息、按动词派生的五态选择、连续触控 10 星柱状评分轨、正片/书籍进度步进、吐槽、隐私开关与移除收藏。
struct CollectionEditSheet: View {
    @State private var model: CollectionEditSheetModel
    private let onCommitted: (@MainActor () -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var stateSelectionNamespace

    init(
        target: CollectionEditTarget,
        container: AppContainer,
        openingSession: AccountSession,
        onCommitted: (@MainActor () -> Void)? = nil
    ) {
        self._model = State(
            initialValue: CollectionEditSheetModel(
                subjectId: target.id,
                fallbackSubject: target.fallbackSubject,
                container: container,
                openingSession: openingSession
            )
        )
        self.onCommitted = onCommitted
    }

    #if DEBUG
    init(
        previewModel: CollectionEditSheetModel,
        onCommitted: (@MainActor () -> Void)? = nil
    ) {
        self._model = State(initialValue: previewModel)
        self.onCommitted = onCommitted
    }
    #endif

    var body: some View {
        NavigationStack {
            Group {
                if let failure = model.activeLoadFailure {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(state: resolvePageFailure(from: failure) as PageState<Never>) {
                            Task { await model.load() }
                        }
                    }
                } else if !model.hasBaseline {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(state: PageState<Never>.loading)
                    }
                } else {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                            headerSection
                            collectionStateSection
                            ratingSection
                            progressSection
                            CollectionTagsSectionView(
                                tagDraft: model.tagDraft,
                                tagInput: $model.tagInput,
                                preferredSource: $model.preferredTagSuggestionSource,
                                activeSource: model.activeTagSuggestionSource,
                                showsSourcePicker: model.showsTagSuggestionSourcePicker,
                                suggestions: model.displayedTagSuggestions,
                                onCommitInput: model.commitTagInput,
                                onToggleSuggestion: model.toggleSuggestedTag,
                                onRemoveTag: model.removeTag
                            )
                            commentAndPrivacySection
                            if model.canUncollect {
                                uncollectSection
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.lg)
                        .padding(.top, ChogumiSpacing.sm)
                        .padding(.bottom, ChogumiSpacing.xxl)
                        .disabled(model.isBusy)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .scrollDismissesKeyboard(.interactively)
                    .chogumiCanvasBackground()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .disabled(model.isBusy)
                    .accessibilityLabel(Text(verbatim: "取消"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard let session = model.currentSession else { return }
                        Task {
                            if await model.save(for: session) {
                                onCommitted?()
                                dismiss()
                            }
                        }
                    } label: {
                        if model.isSaving {
                            ProgressView()
                        } else {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!model.canSave)
                    .accessibilityLabel(Text(verbatim: "保存"))
                }
            }
        }
        .failureNoticeHost(model.notices)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(model.isBusy)
        .task(id: model.currentSession) {
            await model.load()
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
            SubjectPoster(
                rawURL: model.subject?.coverURL,
                quality: .default,
                cornerRadius: ChogumiRadius.sm
            )
            .frame(
                width: ChogumiControlMetrics.collectionSheetPosterSize.width,
                height: ChogumiControlMetrics.collectionSheetPosterSize.height
            )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: model.displayTitle)
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)

                MetaText(model.headerMetaParts)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var collectionStateSection: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.md)
        let innerRadius = ChogumiRadius.concentric(outer: ChogumiRadius.md, padding: ChogumiSpacing.xxs)
        let innerShape = ChogumiCornerShape(radius: innerRadius)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "收藏状态")
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.inkSecondary)

            HStack(spacing: ChogumiSpacing.xxs) {
                ForEach(CollectionType.progressDisplayOrder, id: \.self) { type in
                    let isSelected = model.selectedType == type
                    Button {
                        let animation = ChogumiMotion.resolved(
                            ChogumiMotion.indicator,
                            reducedMotion: reduceMotion
                        )
                        withAnimation(animation) {
                            model.selectedType = type
                        }
                    } label: {
                        VStack(spacing: ChogumiSpacing.xxs) {
                            ChogumiCollectionStatusIcon(
                                collectionType: type,
                                font: ChogumiTypography.actionSecondary,
                                fontWeight: .semibold,
                                imageScale: .small,
                                tint: isSelected
                                    ? ChogumiCollectionStatusSymbol.semanticColor(for: type)
                                    : ChogumiColors.inkSecondary
                            )
                            .accessibilityHidden(true)

                            Text(verbatim: type.displayLabel(for: model.resolvedSubjectType))
                                .font(ChogumiTypography.badge)
                                .fontWeight(isSelected ? .semibold : .medium)
                                .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.vertical, ChogumiSpacing.xs)
                        .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.collectionStateSegmentMinHeight)
                        .background {
                            if isSelected {
                                if reduceMotion {
                                    innerShape
                                        .fill(ChogumiColors.elevated)
                                        .strokeBorder(
                                            ChogumiColors.strokeSubtle,
                                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                        )
                                } else {
                                    innerShape
                                        .fill(ChogumiColors.elevated)
                                        .strokeBorder(
                                            ChogumiColors.strokeSubtle,
                                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                        )
                                        .matchedGeometryEffect(
                                            id: "collectionStateActivePill",
                                            in: stateSelectionNamespace
                                        )
                                }
                            }
                        }
                        .contentShape(innerShape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(ChogumiSpacing.xxs)
            .background(ChogumiColors.surface, in: outerShape)
            .sensoryFeedback(.selection, trigger: model.selectedType)
        }
    }

    private var ratingSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "我的评分")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: ChogumiSpacing.xs)

                HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: model.score > 0 ? String(model.score) : "未评")
                        .font(ChogumiTypography.pageTitle.monospacedDigit())
                        .foregroundStyle(model.score > 0 ? ChogumiColors.warning : ChogumiColors.inkTertiary)

                    Text(verbatim: model.score > 0 ? ratingLevelName(for: model.score) : "点按或滑动评定 1–10 分")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }

            StarBarRatingTrack(score: $model.score)
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        switch model.progressUnit {
        case .episode:
            if model.hasLoadedEpisodeBaseline {
                if !model.mainEpisodes.isEmpty {
                    let currentLabel: String = if model.episodeIndex > 0 {
                        episodeProgressLabel(model.mainEpisodes[min(model.episodeIndex - 1, model.mainEpisodes.count - 1)].sort)
                    } else {
                        "尚未开始"
                    }
                    CollectionProgressStepperRow(
                        title: "当前正片进度",
                        subtitle: currentLabel,
                        countText: ChogumiTextFormatting.episodeCountText(
                            current: model.episodeIndex,
                            total: model.mainEpisodes.count
                        ),
                        canDecrement: model.episodeIndex > 0,
                        canIncrement: model.episodeIndex < model.mainEpisodes.count,
                        onDecrement: { model.episodeIndex = max(0, model.episodeIndex - 1) },
                        onIncrement: { model.episodeIndex = min(model.mainEpisodes.count, model.episodeIndex + 1) }
                    )
                }
            } else if model.episodesFailure != nil {
                HStack(spacing: ChogumiSpacing.sm) {
                    Text(verbatim: "正片进度暂未加载")
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                    Spacer(minLength: 0)
                    ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .surfacePill) {
                        Task { await model.retryEpisodes() }
                    }
                }
            } else {
                HStack(spacing: ChogumiSpacing.sm) {
                    Text(verbatim: "当前正片进度")
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                    Spacer(minLength: 0)
                    ProgressView()
                }
                .frame(minHeight: ChogumiControlMetrics.circularIconSide)
            }

        case .volume:
            VStack(spacing: ChogumiSpacing.xs) {
                CollectionProgressStepperRow(
                    title: "已读话数",
                    subtitle: model.bookEpStatus > 0 ? bookProgressLabel(unit: .ep, value: model.bookEpStatus) : nil,
                    countText: ChogumiTextFormatting.episodeCountText(
                        current: model.bookEpStatus,
                        total: model.maxBookChapters ?? 0
                    ),
                    canDecrement: model.bookEpStatus > 0,
                    canIncrement: model.maxBookChapters.map { model.bookEpStatus < $0 } ?? true,
                    onDecrement: { model.bookEpStatus = max(0, model.bookEpStatus - 1) },
                    onIncrement: {
                        if let maxVal = model.maxBookChapters {
                            model.bookEpStatus = min(maxVal, model.bookEpStatus + 1)
                        } else {
                            model.bookEpStatus += 1
                        }
                    }
                )

                CollectionProgressStepperRow(
                    title: "已读卷数",
                    subtitle: model.bookVolStatus > 0 ? bookProgressLabel(unit: .vol, value: model.bookVolStatus) : nil,
                    countText: ChogumiTextFormatting.episodeCountText(
                        current: model.bookVolStatus,
                        total: model.maxBookVolumes ?? 0
                    ),
                    canDecrement: model.bookVolStatus > 0,
                    canIncrement: model.maxBookVolumes.map { model.bookVolStatus < $0 } ?? true,
                    onDecrement: { model.bookVolStatus = max(0, model.bookVolStatus - 1) },
                    onIncrement: {
                        if let maxVal = model.maxBookVolumes {
                            model.bookVolStatus = min(maxVal, model.bookVolStatus + 1)
                        } else {
                            model.bookVolStatus += 1
                        }
                    }
                )
            }

        case nil:
            EmptyView()
        }
    }

    private var commentAndPrivacySection: some View {
        let fieldShape = ChogumiCornerShape(radius: ChogumiRadius.md)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "短评吐槽")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                TextField("写一句短评（选填）", text: $model.comment, axis: .vertical)
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(CollectionEditSheetMetrics.commentLineRange)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, ChogumiSpacing.sm)
                    .background {
                        fieldShape
                            .fill(ChogumiColors.surface)
                            .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
                    }
            }

            Toggle(isOn: $model.isPrivate) {
                Text(verbatim: "仅自己可见")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
            .tint(ChogumiColors.accent)
        }
    }

    private var uncollectSection: some View {
        Button(role: .destructive) {
            model.isUncollectConfirmationPresented = true
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "trash")
                    .accessibilityHidden(true)
                Text(verbatim: model.isRemoving ? "正在移除收藏…" : "移除收藏")
            }
            .font(ChogumiTypography.actionSecondary)
            .foregroundStyle(ChogumiColors.danger)
            .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .background(
                ChogumiColors.danger.opacity(ChogumiControlMetrics.noticeBannerTintOpacity),
                in: ChogumiCornerShape(radius: ChogumiRadius.md)
            )
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy)
        .confirmationDialog(
            "确定移除这条收藏吗？",
            isPresented: $model.isUncollectConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("移除收藏", role: .destructive) {
                guard let session = model.currentSession else { return }
                Task {
                    if await model.removeCollection(for: session) {
                        onCommitted?()
                        dismiss()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: "将同时清空本作品的收藏记录与观看进度。")
        }
    }
}

// MARK: - 收藏标签编辑区块（自定义输入 + 单排建议横轨）

private struct CollectionTagsSectionView: View {
    let tagDraft: CollectionTagEditorState
    @Binding var tagInput: String
    @Binding var preferredSource: CollectionTagSuggestionSource
    let activeSource: CollectionTagSuggestionSource?
    let showsSourcePicker: Bool
    let suggestions: [CollectionTagSuggestion]
    let onCommitInput: @MainActor () -> Void
    let onToggleSuggestion: @MainActor (String) -> Void
    let onRemoveTag: @MainActor (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let wellShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let transitionAnimation = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)

        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            headerRow

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                if !tagDraft.selectedTags.isEmpty {
                    selectedTagsFlow
                }

                if !tagDraft.selectedTags.isEmpty && tagDraft.showsInputField {
                    Divider()
                        .overlay(ChogumiColors.strokeSubtle)
                }

                if tagDraft.showsInputField {
                    tagInputRow
                }
            }
            .padding(ChogumiSpacing.xs)
            .background {
                wellShape
                    .fill(ChogumiColors.surface)
                    .strokeBorder(
                        tagDraft.problemMessage == nil ? ChogumiColors.strokeSubtle : ChogumiColors.danger,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }

            if let message = tagDraft.problemMessage {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: "exclamationmark.circle")
                        .font(ChogumiTypography.badge)
                        .accessibilityHidden(true)

                    Text(verbatim: message)
                        .font(ChogumiTypography.meta)
                }
                .foregroundStyle(ChogumiColors.danger)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
            }

            if let activeSource, !suggestions.isEmpty {
                suggestionsBlock(activeSource: activeSource)
            }
        }
        .animation(transitionAnimation, value: tagDraft.selectedTags)
        .animation(transitionAnimation, value: tagDraft.problem)
        .animation(transitionAnimation, value: activeSource)
        .sensoryFeedback(.selection, trigger: tagDraft.selectedTags)
    }

    private var headerRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "标签")
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.inkSecondary)

            Spacer(minLength: ChogumiSpacing.xs)

            Text(verbatim: tagDraft.countText)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(tagDraft.isFull ? ChogumiColors.warning : ChogumiColors.inkTertiary)
                .contentTransition(.numericText())
        }
    }

    private var selectedTagsFlow: some View {
        let tokenShape = ChogumiCornerShape(
            radius: ChogumiRadius.concentric(outer: ChogumiRadius.lg, padding: ChogumiSpacing.xs)
        )

        return ChogumiFlowLayout(horizontalSpacing: ChogumiSpacing.xs, verticalSpacing: ChogumiSpacing.xxs) {
            ForEach(tagDraft.selectedTags, id: \.self) { tag in
                Button {
                    onRemoveTag(tag)
                } label: {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: tag)
                            .font(ChogumiTypography.meta)
                            .fontWeight(.medium)
                            .lineLimit(1)

                        Image(systemName: "xmark")
                            .font(ChogumiTypography.numericBadge)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ChogumiColors.accent)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, ChogumiSpacing.xxs)
                    .frame(minHeight: CollectionEditSheetMetrics.tagTokenMinHeight)
                    .background {
                        tokenShape
                            .fill(ChogumiColors.accentSoft)
                            .strokeBorder(
                                ChogumiColors.accent,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    }
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .contentShape(tokenShape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(tag)，移除标签"))
                .accessibilityHint(Text(verbatim: "轻点移除"))
                .accessibilityInputLabels([Text(verbatim: tag)])
            }
        }
    }

    private var tagInputRow: some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: "tag")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .accessibilityHidden(true)

            TextField("添加标签", text: $tagInput)
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .submitLabel(.done)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .frame(minHeight: CollectionEditSheetMetrics.tagTokenMinHeight)
                .onSubmit(onCommitInput)

            if tagDraft.hasPendingInput {
                Button(action: onCommitInput) {
                    SwiftUI.Label {
                        Text(verbatim: "添加标签")
                    } icon: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .labelStyle(.iconOnly)
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: ChogumiControlMetrics.circularIconSide,
                        height: ChogumiControlMetrics.circularIconSide
                    )
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, ChogumiSpacing.xxs)
    }

    private func suggestionsBlock(activeSource: CollectionTagSuggestionSource) -> some View {
        let chipShape = ChogumiCornerShape(radius: ChogumiRadius.sm)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            if showsSourcePicker {
                suggestionSourceHeader
            } else {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: activeSource.systemImage)
                        .font(ChogumiTypography.badge)
                        .accessibilityHidden(true)

                    Text(verbatim: activeSource.displayTitle)
                        .font(ChogumiTypography.meta)
                }
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.top, ChogumiSpacing.xxs)
            }

            ScrollView(.horizontal) {
                LazyHStack(spacing: ChogumiSpacing.xs) {
                    ForEach(suggestions) { suggestion in
                        suggestionChip(
                            suggestion,
                            activeSource: activeSource,
                            shape: chipShape
                        )
                    }
                }
            }
            .id(activeSource)
            .scrollIndicators(.hidden)
            .scrollEdgeEffectHidden(true, for: .all)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, -ChogumiSpacing.lg)
            .contentMargins(.horizontal, ChogumiSpacing.lg, for: .scrollContent)
        }
    }

    @ViewBuilder
    private var suggestionSourceHeader: some View {
        let picker = Picker("标签来源", selection: $preferredSource) {
            ForEach(CollectionTagSuggestionSource.allCases) { source in
                Text(verbatim: source.displayTitle)
                    .tag(source)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)

        if dynamicTypeSize.isAccessibilitySize {
            picker
                .padding(.top, ChogumiSpacing.xxs)
        } else {
            HStack(spacing: 0) {
                picker
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.top, ChogumiSpacing.xxs)
        }
    }

    private func suggestionChip(
        _ suggestion: CollectionTagSuggestion,
        activeSource: CollectionTagSuggestionSource,
        shape: ChogumiCornerShape
    ) -> some View {
        let isSelected = tagDraft.containsTag(suggestion.name)
        let isMutedAtCapacity = !isSelected && tagDraft.isFull
        let countText = suggestion.formattedCount
        let a11yLabel: String = if let countText {
            switch activeSource {
            case .popular: "\(suggestion.name)，\(countText) 人标记"
            case .personal: "\(suggestion.name)，已用于 \(countText) 部作品"
            }
        } else {
            suggestion.name
        }

        return Button {
            onToggleSuggestion(suggestion.name)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xxs) {
                Image(systemName: isSelected ? "checkmark" : "plus")
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)

                Text(verbatim: suggestion.name)
                    .font(ChogumiTypography.meta)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                    .lineLimit(1)

                if let countText {
                    Text(verbatim: countText)
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
            .background {
                shape
                    .fill(isSelected ? ChogumiColors.accentSoft : ChogumiColors.elevated)
                    .strokeBorder(
                        isSelected ? ChogumiColors.accent : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .opacity(isMutedAtCapacity ? ChogumiControlMetrics.disabledButtonOpacity : 1)
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: a11yLabel))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(Text(verbatim: isSelected ? "轻点移除标签" : "轻点添加标签"))
        .accessibilityInputLabels([Text(verbatim: suggestion.name)])
    }
}

// MARK: - 10 星连续触控柱状评分轨

/// 支持点按与连续滑动的 10 星柱状评分轨道（再次点按当前已选星级归零，接入触感反馈与 VoiceOver 可调节动作）。
private struct StarBarRatingTrack: View {
    @Binding var score: Int

    @State private var trackWidth: CGFloat = 0
    @State private var touchDownScore: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: CollectionEditSheetMetrics.barTrackSpacing) {
            ForEach(1...10, id: \.self) { star in
                let isActive = star <= score
                VStack(spacing: ChogumiSpacing.xxs) {
                    Capsule()
                        .fill(isActive ? ChogumiColors.warning : ChogumiColors.surfaceRaised)
                        .frame(
                            height: isActive
                                ? ChogumiControlMetrics.ratingBarActiveHeight
                                : ChogumiControlMetrics.ratingBarInactiveHeight
                        )
                    Text(verbatim: String(star))
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(star == score ? ChogumiColors.warning : ChogumiColors.inkTertiary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: ChogumiControlMetrics.ratingTrackHeight, alignment: .bottom)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            trackWidth = newWidth
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    if touchDownScore == nil {
                        touchDownScore = score
                    }
                    let star = Self.star(atX: value.location.x, trackWidth: trackWidth)
                    if abs(value.translation.width) >= CollectionEditSheetMetrics.tapToggleDistanceLimit {
                        if score != star {
                            score = star
                        }
                    } else if score != star, touchDownScore != star {
                        score = star
                    }
                }
                .onEnded { value in
                    let star = Self.star(atX: value.location.x, trackWidth: trackWidth)
                    let isTap = hypot(value.translation.width, value.translation.height)
                        < CollectionEditSheetMetrics.tapToggleDistanceLimit
                    if isTap, touchDownScore == star {
                        score = 0
                    } else {
                        score = star
                    }
                    touchDownScore = nil
                }
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: score
        )
        .sensoryFeedback(.selection, trigger: score)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "我的评分"))
        .accessibilityValue(
            Text(verbatim: score > 0 ? "\(String(score)) 分，\(ratingLevelName(for: score))" : "未评分")
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                score = min(10, score + 1)
            case .decrement:
                score = max(0, score - 1)
            @unknown default:
                break
            }
        }
    }

    static func star(atX x: CGFloat, trackWidth: CGFloat) -> Int {
        guard trackWidth > 0 else { return 1 }
        let ratio = min(max(x / trackWidth, 0), 0.9999)
        return min(max(Int(floor(ratio * 10)) + 1, 1), 10)
    }
}

private struct CollectionProgressStepperRow: View {
    let title: String
    let subtitle: String?
    let countText: String
    let canDecrement: Bool
    let canIncrement: Bool
    let onDecrement: @MainActor () -> Void
    let onIncrement: @MainActor () -> Void

    var body: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }

            Spacer(minLength: ChogumiSpacing.xs)

            HStack(spacing: ChogumiSpacing.xxs) {
                stepperButton(systemImage: "minus", label: "减少\(title)", enabled: canDecrement, action: onDecrement)

                Text(verbatim: countText)
                    .font(ChogumiTypography.actionSecondary.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .frame(minWidth: CollectionEditSheetMetrics.stepperCountWidth)
                    .multilineTextAlignment(.center)

                stepperButton(systemImage: "plus", label: "增加\(title)", enabled: canIncrement, action: onIncrement)
            }
        }
    }

    private func stepperButton(
        systemImage: String,
        label: String,
        enabled: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            SwiftUI.Label {
                Text(verbatim: label)
            } icon: {
                Image(systemName: systemImage)
            }
            .labelStyle(.iconOnly)
            .font(ChogumiTypography.actionSecondary)
            .foregroundStyle(enabled ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary)
            .frame(width: ChogumiSpacing.xxl, height: ChogumiSpacing.xxl)
            .background(ChogumiColors.surface, in: .circle)
            .frame(
                width: ChogumiControlMetrics.circularIconSide,
                height: ChogumiControlMetrics.circularIconSide
            )
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 共享 Modifier：收藏半屏弹窗与海报长按菜单

private struct CollectionEditSheetPresenter: ViewModifier {
    @Binding var target: CollectionEditTarget?
    let container: AppContainer
    let transitionNamespace: Namespace.ID?
    let onCommitted: (@MainActor () -> Void)?

    private var gatedTargetBinding: Binding<CollectionEditTarget?> {
        Binding(
            get: { container.accountSession?.isAuthenticated == true ? target : nil },
            set: { target = $0 }
        )
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: target) { _, newTarget in
                guard newTarget != nil, !container.isAuthenticated else { return }
                target = nil
                container.makeLoginGate().run {}
            }
            .onChange(of: container.accountSession) { previous, current in
                if let previous, previous.userId != current?.userId { target = nil }
            }
            .sheet(item: gatedTargetBinding) { [openingSession = container.accountSession] item in
                if let openingSession, openingSession.isAuthenticated {
                    CollectionEditSheet(
                        target: item,
                        container: container,
                        openingSession: openingSession,
                        onCommitted: onCommitted
                    )
                    .environment(\.chogumiImageProvider, container.imageDataProvider)
                    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
                    .preferredColorScheme(container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                    .chogumiAnchoredSheetTransition(
                        sourceID: item.transitionSourceID,
                        in: transitionNamespace
                    )
                }
            }
    }
}

extension View {
    /// 挂载共享收藏编辑半屏弹窗；未登录触发时自动经 `LoginGate` 引导登录而不打开空弹窗。
    func collectionEditSheet(
        target: Binding<CollectionEditTarget?>,
        container: AppContainer,
        transitionNamespace: Namespace.ID? = nil,
        onCommitted: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(
            CollectionEditSheetPresenter(
                target: target,
                container: container,
                transitionNamespace: transitionNamespace,
                onCommitted: onCommitted
            )
        )
    }

    /// 挂载与 `SubjectPoster` 解耦的标准收藏上下文菜单（快捷五态标记 + 待提交撤销 + 编辑收藏与评分 + 可选查看详情 + 可选短评预览卡）。
    func subjectCollectionContextMenu(
        subjectId: Int,
        subjectType: SubjectType,
        currentCollectionType: CollectionType?,
        hasPendingMark: Bool = false,
        origin: MarkOrigin,
        cornerRadius: CGFloat = ChogumiRadius.md,
        commentPreview: SubjectCollectionCommentPreview? = nil,
        showsOpenDetail: Bool = true,
        container: AppContainer,
        router: AppRouter? = nil,
        onOpenDetail: (@MainActor () -> Void)? = nil,
        onEditCollection: @escaping @MainActor () -> Void
    ) -> some View {
        subjectPosterContextMenu(cornerRadius: cornerRadius, commentPreview: commentPreview) {
            ForEach(CollectionType.progressDisplayOrder, id: \.self) { type in
                Button {
                    container.makeLoginGate().run {
                        guard let session = container.accountSession else { return }
                        container.collectionMarkCoordinator.mark(
                            origin: origin,
                            subjectId: subjectId,
                            type: type,
                            expectedSession: session
                        )
                    }
                } label: {
                    if currentCollectionType == type {
                        SwiftUI.Label {
                            Text(verbatim: type.displayLabel(for: subjectType))
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text(verbatim: type.displayLabel(for: subjectType))
                    }
                }
            }

            if hasPendingMark {
                Button {
                    guard let session = container.accountSession else { return }
                    container.collectionMarkCoordinator.undo(subjectId: subjectId, expectedSession: session)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "撤销刚才的标记")
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                }
            }

            Divider()

            Button {
                container.makeLoginGate().run {
                    onEditCollection()
                }
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "编辑收藏与评分")
                } icon: {
                    Image(systemName: "square.and.pencil")
                }
            }

            if showsOpenDetail, onOpenDetail != nil || router != nil {
                Button {
                    ChogumiPushZoomRegistry.shared.clearTouchDown()
                    if let onOpenDetail {
                        onOpenDetail()
                    } else {
                        router?.openInAppRoute(.subject(id: subjectId))
                    }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "查看详情")
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                }
            }
        }
    }
}

#if DEBUG
#Preview("Collection Edit Sheet") {
    let container = AppContainer()
    let sample = SubjectBo(
        id: 425998,
        type: .anime,
        name: "Sousou no Frieren",
        nameCn: "葬送的芙莉莲",
        date: "2023-09-29",
        ratingScore: 8.6,
        eps: 28,
        tags: [
            TagBo(name: "奇幻", count: 4_820),
            TagBo(name: "冒险", count: 3_190),
            TagBo(name: "治愈", count: 2_650),
            TagBo(name: "漫改", count: 2_410),
            TagBo(name: "MADHOUSE", count: 1_840),
            TagBo(name: "公路片", count: 960),
        ]
    )
    let episodes = (1...28).map { index in
        EpisodeBo(
            id: 1000 + index,
            subjectId: sample.id,
            type: EpisodeType.normal,
            name: "EP \(index)",
            nameCn: "",
            sort: Double(index),
            ep: Double(index),
            airdate: "2023-09-29"
        )
    }
    let collection = UserCollectionBo(
        subjectId: sample.id,
        subjectType: .anime,
        type: .doing,
        rate: 9,
        tags: ["奇幻", "治愈"],
        epStatus: 12,
        comment: "旅途的余韵与角色塑造极佳。",
        isPrivate: false,
        subject: sample
    )
    var watchStates: [Int: EpisodeStatus] = [:]
    for index in 1...12 {
        watchStates[1000 + index] = .done
    }
    let personalTags = [
        CollectionTagSuggestion(name: "二刷", count: 18),
        CollectionTagSuggestion(name: "奇幻", count: 14),
        CollectionTagSuggestion(name: "作画神回", count: 9),
        CollectionTagSuggestion(name: "2023年秋", count: 6),
    ]
    return CollectionEditSheet(
        previewModel: CollectionEditSheetModel(
            previewSubject: sample,
            previewCollection: collection,
            previewEpisodes: episodes,
            previewWatchStates: watchStates,
            previewPersonalTags: personalTags,
            container: container
        )
    )
}
#endif
