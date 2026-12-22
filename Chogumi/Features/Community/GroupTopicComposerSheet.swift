import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation
import SwiftUI

// MARK: - 解耦共享的小组发帖状态模型（小组详情固定目标 / 圈子底栏选小组发帖 100% 共用）

@Observable
@MainActor
final class GroupTopicComposerModel {
    let container: AppContainer

    var isPresented = false
    /// 可选目标小组清单（圈子底栏发帖时填入用户已加入小组；小组详情固定模式为空数组）。
    private(set) var selectableGroups: [GroupSummaryBo] = []
    /// 是否锁定目标小组（小组详情页内打开时为 `true`，圈子频道打开时为 `false`）。
    private(set) var isGroupLocked = false
    /// 可选小组列表是否仍在加载中（避免首帧闪现「还没有加入小组」空态）。
    private(set) var isLoadingGroups = false
    /// 可选小组列表首载失败（与已确认空列表严格区分，失败时展示可重试错误态而非「还没有加入小组」）。
    private(set) var groupsLoadFailure: Failure?
    private(set) var selectedGroupName = ""
    private(set) var selectedGroupTitle = ""

    var title = ""
    var text = ""
    private(set) var isSubmitting = false
    private(set) var hasSavedDraft = false
    var isGroupPickerPresented = false
    var isTurnstilePresented = false
    var createdTopicIdToOpen: Int?

    @ObservationIgnored private var draftOwner: DraftOwner?
    @ObservationIgnored private var ownerGeneration: UInt64 = 0
    @ObservationIgnored private var editingSession: SessionState?
    @ObservationIgnored private var draftGate = ReaderDraftPersistenceGate()
    @ObservationIgnored private var draftGeneration: UInt64 = 0
    @ObservationIgnored private var composerGeneration: UInt64 = 0
    @ObservationIgnored private var draftPresenceTask: Task<Void, Never>?
    @ObservationIgnored private var draftPersistTask: Task<Void, Never>?
    @ObservationIgnored private var draftRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var draftSaveTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSubmit: (
        groupName: String,
        title: String,
        text: String,
        composerGen: UInt64,
        expectedSession: AccountSession
    )?

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        draftPresenceTask?.cancel()
        draftRestoreTask?.cancel()
        draftSaveTask?.cancel()
    }

    var selectedGroupSummary: GroupSummaryBo? {
        selectableGroups.first(where: { $0.name == selectedGroupName })
    }

    var canSubmit: Bool {
        !selectedGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSubmitting
    }

    /// 预热指定小组是否有未发草稿（用于小组详情右下角撰写钮小红点提示）。
    func refreshSavedDraftPresence(groupName: String) {
        draftPresenceTask?.cancel()
        guard container.isAuthenticated, !groupName.isEmpty else {
            hasSavedDraft = false
            return
        }
        draftGeneration &+= 1
        let gen = draftGeneration
        let persistToAwait = draftPersistTask
        draftPresenceTask = Task { [weak self] in
            await persistToAwait?.value
            guard let self, !Task.isCancelled else { return }
            guard let owner = await self.bindDraftOwnerIfNeeded() else { return }
            guard case .success(let loaded) = try? await self.container.draftRepository.loadPostDraft(
                owner: owner,
                kind: .groupTopic,
                key: groupName
            ) else { return }
            guard !Task.isCancelled,
                  gen == self.draftGeneration,
                  owner.session.sessionState == self.container.sessionState else {
                return
            }
            let hasTitle = !(loaded?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let hasText = !(loaded?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            self.hasSavedDraft = hasTitle || hasText
        }
    }

    /// 固定小组模式打开（供 `GroupDetailScreen` 使用）。
    func openFixed(groupName: String, groupTitle: String) {
        container.makeLoginGate().run { [weak self] in
            guard let self else { return }
            self.composerGeneration &+= 1
            self.editingSession = nil
            self.isGroupLocked = true
            self.isLoadingGroups = false
            self.groupsLoadFailure = nil
            self.selectableGroups = []
            self.selectedGroupName = groupName
            self.selectedGroupTitle = groupTitle.isEmpty ? groupName : groupTitle
            self.title = ""
            self.text = ""
            self.isGroupPickerPresented = false
            self.isTurnstilePresented = false
            self.pendingSubmit = nil
            self.isPresented = true
            self.restoreDraft(for: groupName, expectedComposerGen: self.composerGeneration)
        }
    }

    /// 可选小组模式打开（供 `CircleScreen` 小组 / 超展开频道底栏独立撰写钮使用）。
    func openSelectable(
        availableGroups: [GroupSummaryBo],
        isLoadingGroups: Bool = false,
        groupsFailure: Failure? = nil,
        preferredGroupName: String? = nil
    ) {
        container.makeLoginGate().run { [weak self] in
            guard let self else { return }
            self.composerGeneration &+= 1
            self.editingSession = nil
            self.isGroupLocked = false
            self.isLoadingGroups = isLoadingGroups
            self.groupsLoadFailure = availableGroups.isEmpty ? groupsFailure : nil
            self.selectableGroups = availableGroups
            let chosen = availableGroups.first(where: { $0.name == preferredGroupName }) ?? availableGroups.first
            self.selectedGroupName = chosen?.name ?? ""
            self.selectedGroupTitle = chosen?.title ?? ""
            self.title = ""
            self.text = ""
            self.isGroupPickerPresented = false
            self.isTurnstilePresented = false
            self.pendingSubmit = nil
            self.isPresented = true
            if let chosen {
                self.restoreDraft(for: chosen.name, expectedComposerGen: self.composerGeneration)
            } else {
                self.draftGate.reset()
            }
        }
    }

    /// 在发帖面板内直接弹出目标小组选择器（不关闭发帖面板，完整保留已输入的标题与正文）。
    func openGroupPicker() {
        guard GroupTopicTargetPickerPolicy.canOpenPicker(
            isGroupLocked: isGroupLocked,
            isSubmitting: isSubmitting,
            isTurnstilePresented: isTurnstilePresented,
            availableGroups: selectableGroups
        ) else {
            return
        }
        isGroupPickerPresented = true
    }

    /// 取消并关闭目标小组选择器，原样保留当前标题与正文草稿。
    func dismissGroupPicker() {
        isGroupPickerPresented = false
    }

    /// 切换目标小组：点选当前小组仅收起选择器并保留正文，切换至其他小组时先将旧目标草稿串行落盘再恢复新目标草稿。
    func selectGroup(_ group: GroupSummaryBo) {
        isGroupPickerPresented = false
        let decision = GroupTopicTargetPickerPolicy.resolveSelection(
            candidate: group,
            currentGroupName: selectedGroupName,
            isGroupLocked: isGroupLocked,
            isSubmitting: isSubmitting
        )
        guard case .switchGroup(let previousName, let targetGroup) = decision else { return }
        let previousTitle = title
        let previousText = text
        let expectedSession = editingSession
        let composerGen = composerGeneration

        draftSaveTask?.cancel()
        draftRestoreTask?.cancel()
        if !previousName.isEmpty,
           draftGate.beginTargetTransition(),
           let expectedSession,
           case .authenticated = expectedSession {
            if let existingOwner = draftOwner, existingOwner.session.sessionState == expectedSession {
                stageDraft(key: previousName, title: previousTitle, text: previousText)
            }
            let previousPersist = draftPersistTask
            let repo = container.draftRepository
            let appContainer = container
            let existingOwner = draftOwner
            draftPersistTask = Task<Void, Never> {
                await previousPersist?.value
                if let existingOwner, existingOwner.session.sessionState == expectedSession {
                    _ = try? await repo.savePostDraft(
                        owner: existingOwner,
                        kind: .groupTopic,
                        key: previousName,
                        title: previousTitle,
                        text: previousText
                    )
                    return
                }
                guard appContainer.sessionState == expectedSession,
                      let owner = try? await repo.bind().valueOrNil,
                      owner.session.sessionState == expectedSession,
                      appContainer.sessionState == expectedSession else {
                    return
                }
                _ = try? await repo.savePostDraft(
                    owner: owner,
                    kind: .groupTopic,
                    key: previousName,
                    title: previousTitle,
                    text: previousText
                )
            }
        }

        editingSession = nil
        selectedGroupName = targetGroup.name
        selectedGroupTitle = targetGroup.title
        title = ""
        text = ""
        restoreDraft(for: targetGroup.name, expectedComposerGen: composerGen)
    }

    func updateAvailableGroups(
        _ groups: [GroupSummaryBo],
        isLoading: Bool = false,
        failure: Failure? = nil
    ) {
        guard !isGroupLocked else { return }
        isLoadingGroups = isLoading
        groupsLoadFailure = groups.isEmpty ? failure : nil
        selectableGroups = groups
        if groups.isEmpty {
            isGroupPickerPresented = false
        }
        if selectedGroupName.isEmpty, let first = groups.first {
            selectedGroupName = first.name
            selectedGroupTitle = first.title
            if isPresented {
                restoreDraft(for: first.name, expectedComposerGen: composerGeneration)
            }
        }
    }

    func handleEdited(title nextTitle: String, text nextText: String) {
        guard !isSubmitting, !selectedGroupName.isEmpty else { return }
        draftGate.markUserEdited()
        hasSavedDraft = !nextTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !nextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard container.isAuthenticated else { return }
        let session = container.sessionState
        editingSession = session
        let key = selectedGroupName
        stageDraft(key: key, title: nextTitle, text: nextText)
        scheduleDraftSave(
            key: key,
            title: nextTitle,
            text: nextText,
            expectedComposerGen: composerGeneration,
            expectedSession: session
        )
    }

    func requestSubmit() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let groupName = selectedGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !groupName.isEmpty, !trimmedTitle.isEmpty, !trimmedText.isEmpty, !isSubmitting,
              let expectedSession = container.submissionSession(for: editingSession) else {
            return
        }
        pendingSubmit = (
            groupName: groupName,
            title: trimmedTitle,
            text: trimmedText,
            composerGen: composerGeneration,
            expectedSession: expectedSession
        )
        isGroupPickerPresented = false
        isTurnstilePresented = true
    }

    func cancelTurnstile() {
        isTurnstilePresented = false
        pendingSubmit = nil
    }

    func completeTurnstile(
        token: String,
        onSuccess: (@MainActor (Int, String) -> Void)? = nil,
        onAmbiguousFailure: (@MainActor (String) -> Void)? = nil
    ) {
        isTurnstilePresented = false
        guard let payload = pendingSubmit else { return }
        pendingSubmit = nil
        guard payload.composerGen == composerGeneration else { return }
        submitTopic(
            payload: payload,
            turnstileToken: token,
            onSuccess: onSuccess,
            onAmbiguousFailure: onAmbiguousFailure
        )
    }

    func dismiss() {
        handleSheetDismissed()
    }

    /// 面板经取消按钮或交互下滑收起时统一落盘草稿并复位瞬态弹窗标志（幂等，提交成功后的收起不重写已丢弃草稿）。
    func handleSheetDismissed() {
        guard !isSubmitting else { return }
        flushCurrentDraft()
        composerGeneration &+= 1
        draftRestoreTask?.cancel()
        draftSaveTask?.cancel()
        draftGate.reset()
        editingSession = nil
        isGroupPickerPresented = false
        isTurnstilePresented = false
        pendingSubmit = nil
        isPresented = false
    }

    func handleSessionChange() {
        flushCurrentDraft()
        ownerGeneration &+= 1
        draftGeneration &+= 1
        composerGeneration &+= 1
        draftPresenceTask?.cancel()
        draftRestoreTask?.cancel()
        draftSaveTask?.cancel()
        draftOwner = nil
        editingSession = nil
        draftGate.reset()
        title = ""
        text = ""
        hasSavedDraft = false
        isSubmitting = false
        groupsLoadFailure = nil
        pendingSubmit = nil
        isGroupPickerPresented = false
        isTurnstilePresented = false
        isPresented = false
    }

    func flushCurrentDraft() {
        guard draftGate.canPersistCurrent,
              !selectedGroupName.isEmpty,
              let expectedSession = editingSession,
              case .authenticated = expectedSession else {
            return
        }
        let groupName = selectedGroupName
        let titleSnapshot = title
        let textSnapshot = text
        let repo = container.draftRepository
        let appContainer = container

        if let existingOwner = draftOwner {
            guard existingOwner.session.sessionState == expectedSession else { return }
            stageDraft(key: groupName, title: titleSnapshot, text: textSnapshot)
            let previousPersist = draftPersistTask
            draftPersistTask = Task<Void, Never> {
                await previousPersist?.value
                _ = try? await repo.flushPending()
            }
        } else if container.sessionState == expectedSession {
            let previousPersist = draftPersistTask
            draftPersistTask = Task<Void, Never> {
                await previousPersist?.value
                guard appContainer.sessionState == expectedSession else { return }
                guard let owner = try? await repo.bind().valueOrNil,
                      owner.session.sessionState == expectedSession,
                      appContainer.sessionState == expectedSession else {
                    return
                }
                _ = try? await repo.savePostDraft(
                    owner: owner,
                    kind: .groupTopic,
                    key: groupName,
                    title: titleSnapshot,
                    text: textSnapshot
                )
            }
        }
    }

    func consumeCreatedTopicId() -> Int? {
        let id = createdTopicIdToOpen
        createdTopicIdToOpen = nil
        return id
    }

    // MARK: - Private

    private func submitTopic(
        payload: (
            groupName: String,
            title: String,
            text: String,
            composerGen: UInt64,
            expectedSession: AccountSession
        ),
        turnstileToken: String,
        onSuccess: (@MainActor (Int, String) -> Void)?,
        onAmbiguousFailure: (@MainActor (String) -> Void)?
    ) {
        guard !isSubmitting, payload.composerGen == composerGeneration else { return }
        isSubmitting = true
        let repo = container.groupRepository

        Task { [weak self] in
            defer {
                if self?.composerGeneration == payload.composerGen {
                    self?.isSubmitting = false
                }
            }
            guard let self else { return }
            do {
                let validation = try await self.container.draftRepository.bind(
                    reusing: self.draftOwner,
                    expectedSession: payload.expectedSession
                )
                guard self.composerGeneration == payload.composerGen else { return }
                let owner: DraftOwner
                switch validation {
                case .success(let bound):
                    owner = bound
                    self.draftOwner = bound
                case .failed(let failure):
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                    return
                }
                let outcome = try await repo.createTopic(
                    name: payload.groupName,
                    title: payload.title,
                    content: payload.text,
                    turnstileToken: turnstileToken,
                    expectedSession: payload.expectedSession
                )
                switch outcome {
                case .success(let createdId):
                    if self.composerGeneration == payload.composerGen {
                        self.draftSaveTask?.cancel()
                    }
                    _ = try? await self.container.draftRepository.discardPostDraft(
                        owner: owner,
                        kind: .groupTopic,
                        key: payload.groupName
                    )
                    if self.composerGeneration == payload.composerGen {
                        self.title = ""
                        self.text = ""
                        self.hasSavedDraft = false
                        self.draftGate.reset()
                        self.editingSession = nil
                        self.isGroupPickerPresented = false
                        self.isPresented = false
                        self.createdTopicIdToOpen = createdId
                    }
                    onSuccess?(createdId, payload.groupName)
                case .failed(let failure):
                    if failure.mayHaveReachedServer {
                        onAmbiguousFailure?(payload.groupName)
                    }
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    private func bindDraftOwnerIfNeeded() async -> DraftOwner? {
        let expectedOwnerGen = ownerGeneration
        guard let expectedSession = container.accountSession, expectedSession.isAuthenticated,
              case .success(let bound) = try? await container.draftRepository.bind(
                  reusing: draftOwner,
                  expectedSession: expectedSession
              ), ownerGeneration == expectedOwnerGen, !Task.isCancelled,
              container.accountSession == expectedSession else { return nil }
        draftOwner = bound
        return bound
    }

    private func restoreDraft(for groupName: String, expectedComposerGen: UInt64) {
        draftRestoreTask?.cancel()
        draftGeneration &+= 1
        let gen = draftGeneration
        draftGate.reset()
        let persistToAwait = draftPersistTask

        draftRestoreTask = Task { [weak self] in
            await persistToAwait?.value
            guard let self, !Task.isCancelled else { return }
            guard let owner = await self.bindDraftOwnerIfNeeded() else { return }
            guard let result = try? await self.container.draftRepository.loadPostDraft(
                owner: owner,
                kind: .groupTopic,
                key: groupName
            ) else { return }
            guard !Task.isCancelled,
                  gen == self.draftGeneration,
                  expectedComposerGen == self.composerGeneration,
                  self.selectedGroupName == groupName,
                  owner.session.sessionState == self.container.sessionState else {
                return
            }
            let failure = self.draftGate.restore(result) { loaded in
                self.title = loaded?.title ?? ""
                self.text = loaded?.text ?? ""
                let hasAny = !self.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !self.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                self.hasSavedDraft = hasAny
                self.editingSession = owner.session.sessionState
            }
            if let failure {
                self.container.failureNotices.post(failure: failure) { [weak self] in
                    guard let self,
                          self.isPresented,
                          self.composerGeneration == expectedComposerGen,
                          self.selectedGroupName == groupName,
                          self.draftGeneration == gen,
                          self.container.sessionState == owner.session.sessionState,
                          !self.draftGate.canPersistCurrent else { return }
                    self.restoreDraft(for: groupName, expectedComposerGen: expectedComposerGen)
                }
            }
        }
    }

    private func stageDraft(key: String, title: String, text: String) {
        guard let owner = draftOwner else { return }
        try? container.draftRepository.stagePostDraft(
            owner: owner,
            kind: .groupTopic,
            key: key,
            draft: ComposerDraft(title: title, text: text)
        )
    }

    private func scheduleDraftSave(
        key: String,
        title: String,
        text: String,
        expectedComposerGen: UInt64,
        expectedSession: SessionState
    ) {
        draftSaveTask?.cancel()
        let gen = draftGeneration
        draftSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self,
                  !Task.isCancelled,
                  gen == self.draftGeneration,
                  expectedComposerGen == self.composerGeneration,
                  self.selectedGroupName == key,
                  self.container.sessionState == expectedSession else {
                return
            }
            guard let owner = await self.bindDraftOwnerIfNeeded() else { return }
            guard !Task.isCancelled,
                  gen == self.draftGeneration,
                  expectedComposerGen == self.composerGeneration,
                  self.selectedGroupName == key,
                  owner.session.sessionState == expectedSession,
                  self.container.sessionState == expectedSession else {
                return
            }
            _ = try? await self.container.draftRepository.savePostDraft(
                owner: owner,
                kind: .groupTopic,
                key: key,
                title: title,
                text: text
            )
        }
    }
}

// MARK: - 共享小组发帖弹窗（固定小组 / 可选目标小组通用，全局图标优先规范）

struct GroupTopicComposerSheet: View {
    private enum NestedModal: String, Identifiable {
        case groupPicker
        case turnstile

        var id: String { rawValue }
    }

    @Bindable var model: GroupTopicComposerModel
    let container: AppContainer
    var onOpenAllGroups: (@MainActor () -> Void)? = nil
    var onRetryJoinedGroups: (@MainActor () -> Void)? = nil
    var onTopicCreated: (@MainActor (Int, String) -> Void)? = nil
    var onTopicMaybeCreated: (@MainActor (String) -> Void)? = nil

    private var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

    private var activeNestedModal: Binding<NestedModal?> {
        Binding(
            get: {
                if model.isTurnstilePresented {
                    return .turnstile
                }
                if model.isGroupPickerPresented {
                    return .groupPicker
                }
                return nil
            },
            set: { next in
                switch next {
                case .turnstile:
                    model.isGroupPickerPresented = false
                    model.isTurnstilePresented = true
                case .groupPicker:
                    model.isTurnstilePresented = false
                    model.isGroupPickerPresented = true
                case nil:
                    if model.isTurnstilePresented {
                        model.cancelTurnstile()
                    }
                    if model.isGroupPickerPresented {
                        model.dismissGroupPicker()
                    }
                }
            }
        )
    }

    var body: some View {
        Group {
            if !model.isGroupLocked && model.selectableGroups.isEmpty {
                NavigationStack {
                    Group {
                        if model.isLoadingGroups {
                            VStack(spacing: ChogumiSpacing.sm) {
                                ProgressView()
                                Text(verbatim: "正在读取已加入的小组…")
                                    .font(ChogumiTypography.meta)
                                    .foregroundStyle(ChogumiColors.inkSecondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let failure = model.groupsLoadFailure {
                            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                                PageStatusView(
                                    state: resolvePageFailure(from: failure) as PageState<Never>,
                                    onPrimaryAction: onRetryJoinedGroups
                                )
                            }
                        } else {
                            noJoinedGroupsEmptyState
                        }
                    }
                    .chogumiCanvasBackground()
                    .navigationTitle("发起新话题")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                model.dismiss()
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .accessibilityLabel(Text(verbatim: "取消"))
                            .disabled(model.isSubmitting)
                        }
                    }
                }
            } else {
                ChogumiComposerSheet(
                    navigationTitle: "发起新话题",
                    titleMode: .required(placeholder: "标题（必填）"),
                    titleText: Binding(
                        get: { model.title },
                        set: { next in
                            model.title = next
                            model.handleEdited(title: next, text: model.text)
                        }
                    ),
                    sourceText: Binding(
                        get: { model.text },
                        set: { next in
                            model.text = next
                            model.handleEdited(title: model.title, text: next)
                        }
                    ),
                    placeholder: "写下话题正文…支持 BBCode、表情与贴贴投票",
                    submitAccessibilityLabel: "发布话题",
                    pollPalette: commonReactions,
                    readingTextSize: readingTextSize,
                    isSending: model.isSubmitting,
                    canSubmitExtra: !model.selectedGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    failureNotices: container.failureNotices,
                    onCancel: {
                        model.dismiss()
                    },
                    onSubmit: {
                        model.requestSubmit()
                    }
                ) {
                    if !model.isGroupLocked {
                        VStack(spacing: 0) {
                            targetGroupPickerRow
                            CommunityHairlineDivider(
                                leadingInset: ChogumiReadingMetrics.horizontalMargin,
                                trailingInset: ChogumiReadingMetrics.horizontalMargin
                            )
                        }
                    } else if !model.selectedGroupTitle.isEmpty {
                        HStack(spacing: ChogumiSpacing.xs) {
                            SwiftUI.Label {
                                Text(verbatim: model.selectedGroupTitle)
                            } icon: {
                                Image(systemName: "person.2")
                            }
                            .font(ChogumiTypography.meta.weight(.medium))
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .padding(.vertical, ChogumiSpacing.xxs)
                            .background(ChogumiColors.surface, in: .capsule)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                        .padding(.top, ChogumiSpacing.xxs)
                        .padding(.bottom, ChogumiSpacing.xs)
                    }
                }
                .sheet(item: activeNestedModal) { modal in
                    switch modal {
                    case .groupPicker:
                        GroupTopicTargetPickerSheet(
                            groups: model.selectableGroups,
                            selectedGroupName: model.selectedGroupName,
                            container: container,
                            onSelect: { group in
                                model.selectGroup(group)
                            },
                            onCancel: {
                                model.dismissGroupPicker()
                            }
                        )
                    case .turnstile:
                        TurnstileChallengeSheet(
                            container: container,
                            onVerified: { token in
                                model.completeTurnstile(
                                    token: token,
                                    onSuccess: onTopicCreated,
                                    onAmbiguousFailure: onTopicMaybeCreated
                                )
                            },
                            onCancel: {
                                model.cancelTurnstile()
                            }
                        )
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.isSubmitting)
        .chogumiComposerSheetPresentation()
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }

    private var targetGroupPickerRow: some View {
        let selected = model.selectedGroupSummary
        return Button {
            model.openGroupPicker()
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                if let selected {
                    ChogumiGroupIconView(
                        rawURL: selected.icon,
                        title: selected.title,
                        seedKey: selected.name,
                        size: CommunityLayoutMetrics.topicComposerTargetIconSize,
                        cornerRadius: ChogumiRadius.sm
                    )
                } else {
                    Image(systemName: "person.2.circle")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.accent)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "发布到小组")
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                    Text(verbatim: selected?.title ?? "选择目标小组")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.up.chevron.down")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.isSubmitting)
        .accessibilityLabel(Text(verbatim: "选择发布小组：\(selected?.title ?? "未选择")"))
    }

    private var noJoinedGroupsEmptyState: some View {
        VStack {
            Spacer(minLength: 0)
            EmptyWireframeView(
                style: .list,
                title: "还没有加入小组",
                message: "先加入一个感兴趣的小组，才能在小组内发起新话题。",
                actionTitle: onOpenAllGroups == nil ? nil : "浏览全部小组",
                action: onOpenAllGroups.map { handler in
                    { @MainActor in
                        model.dismiss()
                        handler()
                    }
                }
            )
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 嵌套于发帖面板之上的目标小组选择器（保留发帖面板与草稿，不退回圈子页）

private struct GroupTopicTargetPickerSheet: View {
    let groups: [GroupSummaryBo]
    let selectedGroupName: String
    let container: AppContainer
    let onSelect: @MainActor (GroupSummaryBo) -> Void
    let onCancel: @MainActor () -> Void

    @State private var searchQuery = ""

    private var showsSearchBar: Bool {
        groups.count > CommunityLayoutMetrics.groupPickerSearchThreshold
    }

    private var filteredGroups: [GroupSummaryBo] {
        GroupTopicTargetPickerPolicy.filterGroups(groups, query: searchQuery)
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredGroups.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        EmptyWireframeView(
                            style: .list,
                            title: "没有找到匹配的小组",
                            message: "试试换个关键词，或清空搜索查看全部已加入小组。"
                        )
                    }
                } else {
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(filteredGroups.enumerated()), id: \.element.id) { index, group in
                                if index > 0 {
                                    ChogumiFeatheredDivider(
                                        leadingInset: ChogumiReadingMetrics.horizontalMargin
                                            + CommunityLayoutMetrics.groupPickerRowIconSize
                                            + ChogumiSpacing.sm,
                                        trailingInset: ChogumiReadingMetrics.horizontalMargin
                                    )
                                }
                                groupRow(group)
                            }
                        }
                        .padding(.vertical, ChogumiSpacing.xs)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .scrollDismissesKeyboard(.interactively)
                    .chogumiCanvasBackground()
                }
            }
            .navigationTitle(Text(verbatim: "选择发布小组"))
            .navigationBarTitleDisplayMode(.inline)
            .modifier(
                GroupPickerSearchableModifier(
                    isEnabled: showsSearchBar,
                    query: $searchQuery
                )
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "取消"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }

    private func groupRow(_ group: GroupSummaryBo) -> some View {
        let isSelected = group.name == selectedGroupName
        return Button {
            onSelect(group)
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                ChogumiGroupIconView(
                    rawURL: group.icon,
                    title: group.title,
                    seedKey: group.name,
                    size: CommunityLayoutMetrics.groupPickerRowIconSize,
                    cornerRadius: ChogumiRadius.sm
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: group.title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    if group.members > 0 {
                        Text(verbatim: CommunityPresentation.membersCountText(group.members))
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(ChogumiColors.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct GroupPickerSearchableModifier: ViewModifier {
    let isEnabled: Bool
    @Binding var query: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(verbatim: "搜索已加入的小组")
            )
        } else {
            content
        }
    }
}
