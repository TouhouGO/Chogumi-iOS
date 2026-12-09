import ChogumiData
import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 目录收录半屏面板状态模型

private enum IndexCollectMetrics {
    static let maxCommentLines = 2...3
    static let maxDescriptionLines = 2...3
    static let lowQuotaWarningThreshold = 5
    static let rowStatusIconSize: CGFloat = 22
    static let skeletonRowCount = 4
    static let skeletonTitleWidth: CGFloat = 160
    static let skeletonMetaWidth: CGFloat = 92
    static let skeletonBarHeight: CGFloat = 12
    static let skeletonMetaHeight: CGFloat = 10
}

/// 共享「收入目录」半屏面板模型：
/// - 单一 `Load<[IndexMembership]>` 承载当前账号全部自建目录及对 `target` 的收录状态；
/// - 支持带可选推荐评语的勾选收录/移出，以及内联新建目录（可一键同步收入当前对象）；
/// - 联动 `IndexRepository` 的 5 分钟 15 次编辑配额守卫，写失败时保留草稿并在面板底部展示强类型 `Failure.userMessage`。
@Observable
@MainActor
final class IndexCollectSheetModel {
    let target: IndexTarget
    let container: AppContainer
    let sheetNotices = FailureNoticeCenter()

    private(set) var membershipsLoad: Load<[IndexMembership]> = .pending
    private(set) var inFlightIndexIds: Set<Int> = []
    private(set) var isCreatingIndex = false
    private(set) var remainingQuota: Int = indexEditsPerWindow

    var entryCommentDraft: String = ""
    var isCreateFormExpanded = false
    var newIndexTitle: String = ""
    var newIndexDescription: String = ""
    var newIndexIsPrivate = false
    var addTargetImmediatelyOnCreate = true

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var membershipMutationEpoch: UInt64 = 0
    @ObservationIgnored private var needsReloadAfterMutations = false
    #if DEBUG
    @ObservationIgnored private let isPreviewMode: Bool
    #endif

    init(target: IndexTarget, container: AppContainer) {
        self.target = target
        self.container = container
        #if DEBUG
        self.isPreviewMode = false
        #endif
    }

    #if DEBUG
    /// 供 `#Preview` 使用的确定性静态夹具构造器。
    init(
        previewTarget: IndexTarget,
        previewLoad: Load<[IndexMembership]>,
        previewRemainingQuota: Int = indexEditsPerWindow,
        isCreateFormExpanded: Bool = false,
        container: AppContainer
    ) {
        self.target = previewTarget
        self.membershipsLoad = previewLoad
        self.remainingQuota = previewRemainingQuota
        self.isCreateFormExpanded = isCreateFormExpanded
        self.container = container
        self.isPreviewMode = true
    }
    #endif

    isolated deinit {
        loadTask?.cancel()
    }

    var targetCategoryLabel: String {
        CommunityDisplayText.label(for: target.category)
    }

    var trimmedNewTitle: String {
        newIndexTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isTitleOverLimit: Bool {
        trimmedNewTitle.count > IndexRepository.titleMaxLength
    }

    var canSubmitCreateIndex: Bool {
        !trimmedNewTitle.isEmpty && !isTitleOverLimit && !isCreatingIndex
    }

    var headerMetaParts: [String] {
        var parts = ["\(targetCategoryLabel) #\(String(target.id))"]
        if case .ready(let list, _) = membershipsLoad, !list.isEmpty {
            let collectedCount = list.count { $0.relatedId != nil }
            parts.append("已收入 \(String(collectedCount)) / \(String(list.count)) 个目录")
        }
        if remainingQuota <= IndexCollectMetrics.lowQuotaWarningThreshold {
            parts.append("5 分钟剩余可编辑 \(String(remainingQuota)) 次")
        }
        return parts
    }

    func startIfNeeded() {
        guard case .pending = membershipsLoad else { return }
        reload()
    }

    func reload() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        loadTask?.cancel()
        if membershipsLoad.valueOrNil == nil {
            membershipsLoad = .pending
        }
        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.fetchMemberships(allowRetryOnOverlap: true)
        }
    }

    func refresh() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.fetchMemberships(allowRetryOnOverlap: true)
        }
        loadTask = task
        await task.value
    }

    private func fetchMemberships(allowRetryOnOverlap: Bool) async {
        guard let sessionSnapshot = container.accountSession, sessionSnapshot.isAuthenticated else { return }
        let epochAtStart = membershipMutationEpoch
        let hadActiveMutationAtStart = !inFlightIndexIds.isEmpty || isCreatingIndex
        let repo = container.indexRepository
        let quota = await repo.remainingEditQuota()
        guard !Task.isCancelled, container.accountSession == sessionSnapshot else { return }
        remainingQuota = quota
        do {
            let outcome = try await repo.membershipsOf(target: target, expectedSession: sessionSnapshot)
            guard !Task.isCancelled, container.accountSession == sessionSnapshot else { return }
            let hasActiveMutationNow = !inFlightIndexIds.isEmpty || isCreatingIndex
            let didMutateDuringRead = hadActiveMutationAtStart || membershipMutationEpoch != epochAtStart

            switch outcome {
            case .success(let rows):
                if hasActiveMutationNow {
                    needsReloadAfterMutations = true
                    if membershipsLoad.valueOrNil == nil {
                        membershipsLoad = .ready(rows, fromCache: false)
                        if rows.isEmpty {
                            isCreateFormExpanded = true
                        }
                    }
                    return
                }
                if didMutateDuringRead {
                    if allowRetryOnOverlap {
                        await fetchMemberships(allowRetryOnOverlap: false)
                    }
                    return
                }
                membershipsLoad = .ready(rows, fromCache: false)
                if rows.isEmpty {
                    isCreateFormExpanded = true
                }
            case .failed(let failure):
                guard failure != .sessionChanged else { return }
                if membershipsLoad.valueOrNil != nil {
                    sheetNotices.post(failure: failure) { [weak self] in
                        self?.reload()
                    }
                } else {
                    membershipsLoad = .failed(failure)
                }
            }
        } catch {
            return
        }
    }

    private func finishMutationAndReloadIfNeeded() {
        guard inFlightIndexIds.isEmpty, !isCreatingIndex, needsReloadAfterMutations else { return }
        needsReloadAfterMutations = false
        reload()
    }

    func toggleMembership(_ item: IndexMembership, onCommitted: (@MainActor () -> Void)?) {
        #if DEBUG
        if isPreviewMode {
            if case .ready(var rows, let fromCache) = membershipsLoad,
               let idx = rows.firstIndex(where: { $0.index.id == item.index.id }) {
                let isRemoving = item.relatedId != nil
                let nextTotal = max(0, item.index.total + (isRemoving ? -1 : 1))
                let updatedIndex = IndexBo(
                    id: item.index.id,
                    title: item.index.title,
                    total: nextTotal,
                    creator: item.index.creator,
                    createdAtMillis: item.index.createdAtMillis,
                    isPrivate: item.index.isPrivate
                )
                rows[idx] = IndexMembership(
                    index: updatedIndex,
                    relatedId: isRemoving ? nil : (item.index.id * 10 + 1)
                )
                membershipsLoad = .ready(rows, fromCache: fromCache)
            }
            return
        }
        #endif

        let indexId = item.index.id
        guard !inFlightIndexIds.contains(indexId), !isCreatingIndex else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        membershipMutationEpoch &+= 1
        inFlightIndexIds.insert(indexId)

        Task { [weak self] in
            guard let self else { return }
            defer {
                if self.container.sessionState == sessionSnapshot {
                    self.inFlightIndexIds.remove(indexId)
                    self.finishMutationAndReloadIfNeeded()
                }
            }
            let repo = self.container.indexRepository
            let currentQuota = await repo.remainingEditQuota()
            guard self.container.sessionState == sessionSnapshot else { return }
            self.remainingQuota = currentQuota
            guard currentQuota > 0 else {
                self.sheetNotices.post(failure: .rejected(.indexEditQuotaExceeded))
                return
            }

            do {
                if let relatedId = item.relatedId {
                    let outcome = try await repo.removeEntry(indexId: indexId, relatedId: relatedId, expectedSession: actionSession)
                    let updatedQuota = await repo.remainingEditQuota()
                    guard self.container.sessionState == sessionSnapshot else { return }
                    self.remainingQuota = updatedQuota
                    switch outcome {
                    case .success:
                        self.applyLocalMembershipChange(indexId: indexId, nextRelatedId: nil, deltaTotal: -1)
                        onCommitted?()
                    case .failed(let failure):
                        if failure != .sessionChanged {
                            self.sheetNotices.post(failure: failure)
                        }
                    }
                } else {
                    let note = self.entryCommentDraft
                    let outcome = try await repo.addEntry(
                        indexId: indexId,
                        target: self.target,
                        comment: note,
                        expectedSession: actionSession
                    )
                    let updatedQuota = await repo.remainingEditQuota()
                    guard self.container.sessionState == sessionSnapshot else { return }
                    self.remainingQuota = updatedQuota
                    switch outcome {
                    case .success(let newRelatedId):
                        self.applyLocalMembershipChange(indexId: indexId, nextRelatedId: newRelatedId, deltaTotal: 1)
                        onCommitted?()
                    case .failed(let failure):
                        if failure != .sessionChanged {
                            self.sheetNotices.post(failure: failure)
                        }
                    }
                }
            } catch {
                return
            }
        }
    }

    func createNewIndex(onCommitted: (@MainActor () -> Void)?) {
        let rawTitleSnapshot = newIndexTitle
        let rawDescSnapshot = newIndexDescription
        let title = trimmedNewTitle
        guard !title.isEmpty, !isTitleOverLimit, !isCreatingIndex else { return }
        let desc = rawDescSnapshot.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPrivate = newIndexIsPrivate
        let shouldAddImmediately = addTargetImmediatelyOnCreate
        let note = entryCommentDraft

        #if DEBUG
        if isPreviewMode {
            let existing = membershipsLoad.valueOrNil ?? []
            let nextId = (existing.map(\.index.id).max() ?? 1000) + 1
            let created = IndexMembership(
                index: IndexBo(
                    id: nextId,
                    title: title,
                    total: shouldAddImmediately ? 1 : 0,
                    isPrivate: isPrivate
                ),
                relatedId: shouldAddImmediately ? (nextId * 10 + 1) : nil
            )
            membershipsLoad = .ready([created] + existing, fromCache: false)
            if newIndexTitle == rawTitleSnapshot, newIndexDescription == rawDescSnapshot {
                newIndexTitle = ""
                newIndexDescription = ""
                isCreateFormExpanded = false
            }
            return
        }
        #endif

        guard let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let sessionSnapshot = actionSession.sessionState
        membershipMutationEpoch &+= 1
        isCreatingIndex = true

        Task { [weak self] in
            guard let self else { return }
            defer {
                if self.container.sessionState == sessionSnapshot {
                    self.isCreatingIndex = false
                    self.finishMutationAndReloadIfNeeded()
                }
            }
            let repo = self.container.indexRepository
            let currentQuota = await repo.remainingEditQuota()
            guard self.container.sessionState == sessionSnapshot else { return }
            self.remainingQuota = currentQuota
            guard currentQuota > 0 else {
                self.sheetNotices.post(failure: .rejected(.indexEditQuotaExceeded))
                return
            }

            do {
                let createOutcome = try await repo.createIndex(
                    title: title,
                    description: desc,
                    isPrivate: isPrivate,
                    expectedSession: actionSession
                )
                let postCreateQuota = await repo.remainingEditQuota()
                guard self.container.sessionState == sessionSnapshot else { return }
                self.remainingQuota = postCreateQuota
                switch createOutcome {
                case .failed(let failure):
                    if failure != .sessionChanged {
                        self.sheetNotices.post(failure: failure)
                    }
                    return

                case .success(let newIndexId):
                    self.membershipMutationEpoch &+= 1
                    let baseMembership = IndexMembership(
                        index: IndexBo(
                            id: newIndexId,
                            title: title,
                            total: 0,
                            createdAtMillis: self.container.appTime.nowMillis,
                            isPrivate: isPrivate
                        ),
                        relatedId: nil
                    )
                    let currentRows = self.membershipsLoad.valueOrNil ?? []
                    self.membershipsLoad = .ready([baseMembership] + currentRows, fromCache: false)
                    if self.newIndexTitle == rawTitleSnapshot,
                       self.newIndexDescription == rawDescSnapshot {
                        self.newIndexTitle = ""
                        self.newIndexDescription = ""
                        self.isCreateFormExpanded = false
                    }

                    guard shouldAddImmediately else {
                        onCommitted?()
                        return
                    }

                    guard await repo.remainingEditQuota() > 0 else {
                        guard self.container.sessionState == sessionSnapshot else { return }
                        self.remainingQuota = 0
                        self.sheetNotices.post(failure: .rejected(.indexEditQuotaExceeded))
                        onCommitted?()
                        return
                    }

                    let addOutcome = try await repo.addEntry(
                        indexId: newIndexId,
                        target: self.target,
                        comment: note,
                        expectedSession: actionSession
                    )
                    let postAddQuota = await repo.remainingEditQuota()
                    guard self.container.sessionState == sessionSnapshot else { return }
                    self.remainingQuota = postAddQuota
                    switch addOutcome {
                    case .success(let relatedId):
                        self.applyLocalMembershipChange(indexId: newIndexId, nextRelatedId: relatedId, deltaTotal: 1)
                        onCommitted?()
                    case .failed(let failure):
                        if failure != .sessionChanged {
                            self.sheetNotices.post(failure: failure)
                        }
                        onCommitted?()
                    }
                }
            } catch {
                return
            }
        }
    }

    private func applyLocalMembershipChange(indexId: Int, nextRelatedId: Int?, deltaTotal: Int) {
        membershipMutationEpoch &+= 1
        guard case .ready(var rows, let fromCache) = membershipsLoad,
              let idx = rows.firstIndex(where: { $0.index.id == indexId }) else {
            return
        }
        let old = rows[idx].index
        let updated = IndexBo(
            id: old.id,
            title: old.title,
            total: max(0, old.total + deltaTotal),
            creator: old.creator,
            createdAtMillis: old.createdAtMillis,
            isPrivate: old.isPrivate
        )
        rows[idx] = IndexMembership(index: updated, relatedId: nextRelatedId)
        membershipsLoad = .ready(rows, fromCache: fromCache)
    }
}

// MARK: - 目录收录半屏弹窗视图

/// 跨作品详情、单集讨论与角色/人物页复用的原生「收入目录」半屏弹窗。
struct IndexCollectSheet: View {
    @State private var model: IndexCollectSheetModel
    private let onCommitted: (@MainActor () -> Void)?

    @Environment(\.dismiss) private var dismiss

    init(
        target: IndexTarget,
        container: AppContainer,
        onCommitted: (@MainActor () -> Void)? = nil
    ) {
        self._model = State(initialValue: IndexCollectSheetModel(target: target, container: container))
        self.onCommitted = onCommitted
    }

    #if DEBUG
    init(
        previewModel: IndexCollectSheetModel,
        onCommitted: (@MainActor () -> Void)? = nil
    ) {
        self._model = State(initialValue: previewModel)
        self.onCommitted = onCommitted
    }
    #endif

    var body: some View {
        NavigationStack {
            contentStage
                .navigationTitle(Text(verbatim: "收入目录"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                        }
                        .accessibilityLabel(Text(verbatim: "完成"))
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            model.isCreateFormExpanded.toggle()
                        } label: {
                            SwiftUI.Label {
                                Text(verbatim: model.isCreateFormExpanded ? "收起新建目录" : "新建目录")
                            } icon: {
                                Image(systemName: model.isCreateFormExpanded ? "chevron.up" : "plus")
                            }
                            .labelStyle(.iconOnly)
                            .font(ChogumiTypography.actionSecondary)
                        }
                        .disabled(model.isCreatingIndex)
                    }
                }
        }
        .failureNoticeHost(model.sheetNotices)
        .sensoryFeedback(.selection, trigger: feedbackTriggerCount)
        .onChange(of: model.container.accountSession) { previous, current in
            guard let current, current.isAuthenticated, previous?.userId == current.userId else {
                dismiss()
                return
            }
            model.reload()
        }
        .task(id: model.target) {
            model.startIfNeeded()
        }
    }

    private var feedbackTriggerCount: Int {
        guard case .ready(let rows, _) = model.membershipsLoad else { return 0 }
        return rows.count { $0.relatedId != nil }
    }

    @ViewBuilder
    private var contentStage: some View {
        switch model.membershipsLoad {
        case .pending:
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    headerBanner
                    IndexCollectSkeletonList()
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .chogumiCanvasBackground()

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: refreshFromStage
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.reload() }
                )
            }

        case .ready(let rows, _):
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    headerBanner

                    noteInputCard

                    if model.isCreateFormExpanded {
                        createIndexCard
                    }

                    if rows.isEmpty {
                        emptyIndexesCard
                    } else {
                        membershipsListSection(rows: rows)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await model.refresh()
            }
            .chogumiCanvasBackground()
        }
    }

    private var refreshFromStage: @Sendable () async -> Void {
        let sheetModel = model
        return { @MainActor in
            await sheetModel.refresh()
        }
    }

    private var headerBanner: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            MetaText(
                model.headerMetaParts,
                font: ChogumiTypography.meta.monospacedDigit(),
                color: ChogumiColors.inkSecondary,
                lineLimit: 2
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var noteInputCard: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "收录评语（可选，新增收入时附带）")
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.inkSecondary)

            TextField(
                "",
                text: $model.entryCommentDraft,
                prompt: Text(verbatim: "写一句推荐理由或分组备注…")
                    .foregroundStyle(ChogumiColors.inkTertiary),
                axis: .vertical
            )
            .font(ChogumiTypography.bodyReading)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .lineLimit(IndexCollectMetrics.maxCommentLines)
            .disabled(model.isCreatingIndex || !model.inFlightIndexIds.isEmpty)
        }
        .padding(ChogumiSpacing.md)
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
    }

    private var createIndexCard: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let charCount = model.trimmedNewTitle.count
        let maxLen = IndexRepository.titleMaxLength

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "新建个人目录")
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer(minLength: ChogumiSpacing.xs)

                Text(verbatim: "\(String(charCount))/\(String(maxLen))")
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(model.isTitleOverLimit ? ChogumiColors.danger : ChogumiColors.inkTertiary)
            }

            TextField(
                "",
                text: $model.newIndexTitle,
                prompt: Text(verbatim: "目录标题（必填）")
                    .foregroundStyle(ChogumiColors.inkTertiary)
            )
            .font(ChogumiTypography.bodyReading)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .disabled(model.isCreatingIndex)
            .padding(.horizontal, ChogumiSpacing.sm)
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
            .background(
                ChogumiCornerShape(radius: ChogumiRadius.md)
                    .fill(ChogumiColors.surface)
                    .strokeBorder(
                        model.isTitleOverLimit ? ChogumiColors.danger : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            )

            TextField(
                "",
                text: $model.newIndexDescription,
                prompt: Text(verbatim: "目录简介（可选）")
                    .foregroundStyle(ChogumiColors.inkTertiary),
                axis: .vertical
            )
            .font(ChogumiTypography.bodyReading)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .lineLimit(IndexCollectMetrics.maxDescriptionLines)
            .disabled(model.isCreatingIndex)
            .padding(ChogumiSpacing.sm)
            .background(
                ChogumiCornerShape(radius: ChogumiRadius.md)
                    .fill(ChogumiColors.surface)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            )

            Toggle(isOn: $model.newIndexIsPrivate) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "仅自己可见")
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                    Text(verbatim: "开启后不在公开目录列表展示")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }
            .tint(ChogumiColors.accent)
            .disabled(model.isCreatingIndex)

            Toggle(isOn: $model.addTargetImmediatelyOnCreate) {
                Text(verbatim: "创建后立即收入当前\(model.targetCategoryLabel)")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
            .tint(ChogumiColors.accent)
            .disabled(model.isCreatingIndex)

            HStack(spacing: ChogumiSpacing.sm) {
                ChogumiSecondaryButton("取消", systemImage: "xmark", variant: .surfacePill) {
                    model.isCreateFormExpanded = false
                }
                .disabled(model.isCreatingIndex)

                Spacer(minLength: 0)

                ChogumiPrimaryButton(
                    variant: .solidAccent,
                    action: {
                        model.createNewIndex(onCommitted: onCommitted)
                    }
                ) {
                    if model.isCreatingIndex {
                        ProgressView()
                    } else {
                        SwiftUI.Label {
                            Text(verbatim: model.addTargetImmediatelyOnCreate ? "创建并收入" : "创建目录")
                        } icon: {
                            Image(systemName: "folder.badge.plus")
                        }
                    }
                }
                .disabled(!model.canSubmitCreateIndex)
            }
        }
        .padding(ChogumiSpacing.md)
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
    }

    private var emptyIndexesCard: some View {
        VStack(spacing: ChogumiSpacing.md) {
            EmptyWireframeArtwork(style: .list)

            VStack(spacing: ChogumiSpacing.xs) {
                Text(verbatim: "还没有自建目录")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: "创建一个个人目录，即可按主题整理作品、章节、角色与人物。")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: ChogumiControlMetrics.stateCopyMaxWidth)
            }

            if !model.isCreateFormExpanded {
                ChogumiPrimaryButton("新建第一个目录", systemImage: "plus", variant: .solidAccent) {
                    model.isCreateFormExpanded = true
                }
            }
        }
        .padding(.vertical, ChogumiSpacing.xl)
        .frame(maxWidth: .infinity)
    }

    private func membershipsListSection(rows: [IndexMembership]) -> some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "我的目录")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .padding(.top, ChogumiSpacing.xxs)

            VStack(spacing: ChogumiSpacing.xs) {
                ForEach(rows, id: \.index.id) { item in
                    membershipRow(item)
                }
            }
        }
    }

    private func membershipRow(_ item: IndexMembership) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let isCollected = item.relatedId != nil
        let isBusy = model.inFlightIndexIds.contains(item.index.id)

        var metaParts: [String] = ["\(String(item.index.total)) 项"]
        if item.index.isPrivate {
            metaParts.append("私密")
        }
        if isCollected {
            metaParts.append("已收录")
        }

        return Button {
            model.toggleMembership(item, onCommitted: onCommitted)
        } label: {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    HStack(alignment: .center, spacing: ChogumiSpacing.xxs) {
                        if item.index.isPrivate {
                            Image(systemName: "lock.fill")
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .accessibilityHidden(true)
                        }

                        Text(verbatim: item.index.title)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    MetaText(
                        metaParts,
                        font: ChogumiTypography.meta.monospacedDigit(),
                        color: isCollected ? ChogumiColors.accent : ChogumiColors.inkSecondary,
                        lineLimit: 1
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isBusy {
                    ProgressView()
                        .frame(
                            width: IndexCollectMetrics.rowStatusIconSize,
                            height: IndexCollectMetrics.rowStatusIconSize
                        )
                } else {
                    Image(systemName: isCollected ? "checkmark.circle.fill" : "circle")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(isCollected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(ChogumiSpacing.md)
            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .background {
                shape
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(
                        isCollected ? ChogumiColors.accent.opacity(0.45) : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isBusy || model.isCreatingIndex)
        .accessibilityLabel(
            Text(verbatim: "\(item.index.title)，\(isCollected ? "已收录，轻点移出" : "未收录，轻点收入")")
        )
    }
}

private struct IndexCollectSkeletonList: View {
    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        VStack(spacing: ChogumiSpacing.xs) {
            ForEach(0..<IndexCollectMetrics.skeletonRowCount, id: \.self) { _ in
                HStack(spacing: ChogumiSpacing.sm) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: IndexCollectMetrics.skeletonTitleWidth,
                                height: IndexCollectMetrics.skeletonBarHeight
                            )
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: IndexCollectMetrics.skeletonMetaWidth,
                                height: IndexCollectMetrics.skeletonMetaHeight
                            )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Circle()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: IndexCollectMetrics.rowStatusIconSize,
                            height: IndexCollectMetrics.rowStatusIconSize
                        )
                }
                .padding(ChogumiSpacing.md)
                .background {
                    shape
                        .fill(ChogumiColors.elevated)
                        .strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 共享 Modifier：目录收录半屏弹窗（统一经 LoginGate 门控）

private struct IdentifiableIndexTarget: Identifiable, Equatable {
    let target: IndexTarget

    var id: String {
        "\(String(target.category.rawValue)):\(String(target.id))"
    }
}

private struct IndexCollectSheetPresenter: ViewModifier {
    @Binding var target: IndexTarget?
    let container: AppContainer
    let onCommitted: (@MainActor () -> Void)?

    private var gatedTargetBinding: Binding<IdentifiableIndexTarget?> {
        Binding(
            get: {
                guard container.isAuthenticated, let target else { return nil }
                return IdentifiableIndexTarget(target: target)
            },
            set: { wrapped in
                target = wrapped?.target
            }
        )
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: target) { _, newTarget in
                guard newTarget != nil, !container.isAuthenticated else { return }
                target = nil
                container.makeLoginGate().run {}
            }
            .sheet(item: gatedTargetBinding) { wrapped in
                IndexCollectSheet(
                    target: wrapped.target,
                    container: container,
                    onCommitted: onCommitted
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(container.preferredColorScheme)
                .tint(ChogumiColors.accent)
            }
    }
}

extension View {
    /// 挂载共享「收入目录」半屏弹窗；未登录触发时自动经 `LoginGate` 引导至登录页而不打开空弹窗。
    func indexCollectSheet(
        target: Binding<IndexTarget?>,
        container: AppContainer,
        onCommitted: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(
            IndexCollectSheetPresenter(
                target: target,
                container: container,
                onCommitted: onCommitted
            )
        )
    }
}

#if DEBUG
#Preview("Index Collect Sheet - Loaded") {
    let container = AppContainer()
    let sampleRows = [
        IndexMembership(
            index: IndexBo(id: 50101, title: "年度奇幻与公路动画精选", total: 18, isPrivate: false),
            relatedId: 9001
        ),
        IndexMembership(
            index: IndexBo(id: 50102, title: "配乐与演出备忘单", total: 9, isPrivate: true),
            relatedId: nil
        ),
        IndexMembership(
            index: IndexBo(id: 50103, title: "周末二刷片单", total: 24, isPrivate: false),
            relatedId: nil
        ),
    ]
    return IndexCollectSheet(
        previewModel: IndexCollectSheetModel(
            previewTarget: IndexTarget(category: .subject, id: 425998),
            previewLoad: .ready(sampleRows, fromCache: false),
            previewRemainingQuota: 4,
            container: container
        )
    )
}

#Preview("Index Collect Sheet - Empty") {
    let container = AppContainer()
    return IndexCollectSheet(
        previewModel: IndexCollectSheetModel(
            previewTarget: IndexTarget(category: .character, id: 12001),
            previewLoad: .ready([], fromCache: false),
            isCreateFormExpanded: true,
            container: container
        )
    )
}
#endif
