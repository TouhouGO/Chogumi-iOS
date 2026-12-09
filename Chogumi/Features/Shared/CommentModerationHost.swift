import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import SwiftUI

// MARK: - 全应用共享评论与用户审核控制器（举报面板 + 绝交二次确认）

/// 挂接于页面级（绝不放进懒加载楼层行）的审核控制器：
/// - 统一承接他人主页用户举报与全 7 类评论区楼层举报/绝交；
/// - 经 `reportRound` 轮次递增与 `expectedSession` 会话核验阻断关闭面板或切换账号后的过期写回；
/// - 举报成功原地切至服务端致谢态，失败（含 409 重复举报）保留面板并在面板内 `reportNotices` 提示；
/// - 绝交成功静默更新 `BlocklistRepository` 使已展示楼层实时隐藏，零多余成功提示。
@Observable
@MainActor
final class CommentModerationController {
    let container: AppContainer

    var reportDraft: ModerationReportDraft?
    var pendingBlockConfirm: ModerationBlockConfirm?
    let reportNotices = FailureNoticeCenter()

    @ObservationIgnored private var reportRound: UInt64 = 0
    @ObservationIgnored private var reportInitiatingAccountId: Int?
    @ObservationIgnored private var reportSubmitTask: Task<Void, Never>?

    @ObservationIgnored private var blockGeneration: UInt64 = 0
    @ObservationIgnored private var blockInitiatingAccountId: Int?
    @ObservationIgnored private var blockSubmitTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        reportSubmitTask?.cancel()
        blockSubmitTask?.cancel()
    }

    func perform(_ action: CommentFloorModerationAction) {
        container.makeLoginGate().run { [weak self] in
            guard let self,
                  case .authenticated(let account) = self.container.sessionState else { return }
            switch action {
            case .report(let target, let displayName):
                self.reportRound &+= 1
                self.reportInitiatingAccountId = account.userId
                self.reportSubmitTask?.cancel()
                self.reportSubmitTask = nil
                self.reportNotices.clearAll()
                self.reportDraft = ModerationReportDraft(
                    target: target,
                    displayName: displayName
                )

            case .block(let username, let displayName, let sourceAnchorID):
                let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                self.blockInitiatingAccountId = account.userId
                self.pendingBlockConfirm = ModerationBlockConfirm(
                    username: trimmed,
                    displayName: displayName,
                    sourceAnchorID: sourceAnchorID
                )
            }
        }
    }

    func selectReportReason(_ reason: UserReportReason) {
        reportDraft?.selectReason(reason)
    }

    func updateReportComment(_ comment: String) {
        reportDraft?.updateComment(comment)
    }

    func submitReport() {
        guard var draft = reportDraft,
              draft.canSubmit,
              let reason = draft.selectedReason,
              let initiatingAccountId = reportInitiatingAccountId,
              case .authenticated(let currentAccount) = container.sessionState,
              currentAccount.userId == initiatingAccountId else { return }
        draft.isSubmitting = true
        reportDraft = draft
        reportRound &+= 1
        let round = reportRound
        let trimmedComment = draft.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let repo = container.userRepository
        let tokenStore = container.tokenStore

        reportSubmitTask?.cancel()
        reportSubmitTask = Task { [weak self] in
            do {
                let capturedSession = try await tokenStore.session()
                guard let self,
                      !Task.isCancelled,
                      round == self.reportRound else { return }
                guard capturedSession.isAuthenticated,
                      capturedSession.userId == initiatingAccountId,
                      case .authenticated(let activeAccount) = self.container.sessionState,
                      activeAccount.userId == initiatingAccountId else {
                    self.closeReport()
                    return
                }
                let outcome = try await repo.report(
                    target: draft.target,
                    reason: reason,
                    comment: trimmedComment.isEmpty ? nil : trimmedComment,
                    expectedSession: capturedSession
                )
                guard !Task.isCancelled, round == self.reportRound else { return }
                switch outcome {
                case .success(let message):
                    self.reportNotices.clearAll()
                    self.reportDraft?.isSubmitting = false
                    let resolved = message.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.reportDraft?.submittedMessage = resolved.isEmpty
                        ? "已收到你的举报，感谢共同维护社区环境。"
                        : resolved

                case .failed(let failure):
                    self.reportDraft?.isSubmitting = false
                    if failure == .notLoggedIn {
                        self.closeReport()
                        self.container.requestLogin()
                    } else if failure == .sessionChanged {
                        self.closeReport()
                    } else {
                        self.reportNotices.post(failure: failure)
                    }
                }
            } catch {
                guard let self, round == self.reportRound else { return }
                self.reportDraft?.isSubmitting = false
            }
        }
    }

    func closeReport() {
        reportRound &+= 1
        reportInitiatingAccountId = nil
        reportSubmitTask?.cancel()
        reportSubmitTask = nil
        reportDraft = nil
        reportNotices.clearAll()
    }

    func handleReportSheetDismissed() {
        reportRound &+= 1
        reportInitiatingAccountId = nil
        reportSubmitTask?.cancel()
        reportSubmitTask = nil
        reportNotices.clearAll()
    }

    func dismissBlockConfirm() {
        pendingBlockConfirm = nil
        blockInitiatingAccountId = nil
    }

    func confirmBlock() {
        guard let confirm = pendingBlockConfirm else { return }
        let initiatingAccountId = blockInitiatingAccountId
        pendingBlockConfirm = nil
        blockInitiatingAccountId = nil
        guard let initiatingAccountId,
              case .authenticated(let currentAccount) = container.sessionState,
              currentAccount.userId == initiatingAccountId else { return }

        blockGeneration &+= 1
        let gen = blockGeneration
        let repo = container.userRepository
        let tokenStore = container.tokenStore

        blockSubmitTask?.cancel()
        blockSubmitTask = Task { [weak self] in
            do {
                let capturedSession = try await tokenStore.session()
                guard let self,
                      !Task.isCancelled,
                      gen == self.blockGeneration,
                      capturedSession.isAuthenticated,
                      capturedSession.userId == initiatingAccountId,
                      case .authenticated(let activeAccount) = self.container.sessionState,
                      activeAccount.userId == initiatingAccountId else { return }
                let outcome = try await repo.addUserToBlocklist(
                    username: confirm.username,
                    expectedSession: capturedSession
                )
                guard !Task.isCancelled, gen == self.blockGeneration else { return }
                if case .failed(let failure) = outcome {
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

    func handleSessionChange() {
        closeReport()
        pendingBlockConfirm = nil
        blockInitiatingAccountId = nil
        blockGeneration &+= 1
        blockSubmitTask?.cancel()
        blockSubmitTask = nil
    }
}

// MARK: - 全应用唯一举报面板（用户主页与全部评论区复用）

struct ModerationReportSheet: View {
    @Bindable var controller: CommentModerationController
    let container: AppContainer

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let draft = controller.reportDraft
        let navTitle = draft?.sheetTitle ?? "举报"

        NavigationStack {
            Group {
                if let draft {
                    if let submitted = draft.submittedMessage {
                        submittedConfirmationView(message: submitted)
                    } else {
                        reportForm(draft: draft)
                    }
                }
            }
            .navigationTitle(Text(verbatim: navTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        controller.closeReport()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .disabled(draft?.isSubmitting == true)
                    .accessibilityLabel(Text(verbatim: "关闭"))
                }

                if draft?.submittedMessage == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        if draft?.isSubmitting == true {
                            ProgressView()
                        } else {
                            Button {
                                controller.submitReport()
                            } label: {
                                Image(systemName: "paperplane.fill")
                            }
                            .disabled(draft?.canSubmit != true)
                            .accessibilityLabel(Text(verbatim: "提交举报"))
                        }
                    }
                }
            }
        }
        .failureNoticeHost(controller.reportNotices)
        .interactiveDismissDisabled(draft?.isSubmitting == true)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
        .environment(\.chogumiThemePalette, container.themePalette)
    }

    private func submittedConfirmationView(message: String) -> some View {
        VStack(spacing: ChogumiSpacing.lg) {
            Spacer(minLength: 0)
            Image(systemName: "checkmark.circle.fill")
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(ChogumiColors.accent)
                .accessibilityHidden(true)
            Text(verbatim: message)
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, ChogumiSpacing.lg)
            ChogumiPrimaryButton("完成", systemImage: "checkmark", variant: .solidAccent) {
                controller.closeReport()
                dismiss()
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .chogumiCanvasBackground()
    }

    private func reportForm(draft: ModerationReportDraft) -> some View {
        let commentBinding = Binding<String>(
            get: { controller.reportDraft?.comment ?? "" },
            set: { controller.updateReportComment($0) }
        )

        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                VStack(spacing: 0) {
                    ForEach(Array(UserReportReason.allCases.enumerated()), id: \.element.id) { index, reason in
                        if index > 0 {
                            ChogumiFeatheredDivider(
                                leadingInset: ChogumiSpacing.md,
                                trailingInset: ChogumiSpacing.md
                            )
                        }
                        let selected = draft.selectedReason == reason
                        Button {
                            controller.selectReportReason(reason)
                        } label: {
                            HStack(spacing: ChogumiSpacing.sm) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                                    .accessibilityHidden(true)

                                Text(verbatim: reason.label)
                                    .font(ChogumiTypography.bodyReading)
                                    .foregroundStyle(ChogumiColors.inkPrimary)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, ChogumiSpacing.md)
                            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(draft.isSubmitting)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .background(ChogumiColors.elevated, in: ChogumiCornerShape(radius: ChogumiRadius.lg))
                .overlay {
                    ChogumiCornerShape(radius: ChogumiRadius.lg)
                        .strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: "补充说明（可选）")
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkSecondary)

                        Spacer(minLength: 0)

                        Text(
                            verbatim: "\(String(draft.comment.count)) / \(String(ModerationReportDraft.maxCommentLength))"
                        )
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                    }

                    TextField(
                        "",
                        text: commentBinding,
                        prompt: Text(verbatim: "可简要描述违规情况…").foregroundStyle(ChogumiColors.inkTertiary),
                        axis: .vertical
                    )
                    .lineLimit(3...6)
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .disabled(draft.isSubmitting)
                    .padding(ChogumiSpacing.sm)
                    .background(
                        ChogumiCornerShape(radius: ChogumiRadius.md)
                            .fill(ChogumiColors.elevated)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    )
                }
            }
            .padding(ChogumiSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
    }
}

// MARK: - 视图宿主修饰器（独立节点挂载，避免与同页其他 Sheet / Dialog 冲突）

private struct ModerationReportSheetHostModifier: ViewModifier {
    @Bindable var controller: CommentModerationController
    let container: AppContainer

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .sheet(
                        isPresented: Binding(
                            get: { controller.reportDraft != nil },
                            set: { if !$0 { controller.closeReport() } }
                        ),
                        onDismiss: {
                            controller.handleReportSheetDismissed()
                        }
                    ) {
                        ModerationReportSheet(controller: controller, container: container)
                    }
            }
            .onChange(of: container.sessionState) { _, _ in
                controller.handleSessionChange()
            }
    }
}

extension EnvironmentValues {
    @Entry var commentModerationController: CommentModerationController? = nil
}

private struct CommentModerationHostModifier: ViewModifier {
    @Bindable var controller: CommentModerationController
    let container: AppContainer

    func body(content: Content) -> some View {
        content
            .environment(\.commentModerationController, controller)
            .moderationReportSheet(controller: controller, container: container)
    }
}

extension View {
    /// 挂载页面级评论审核宿主（共享举报面板 + 绝交二次确认 + 会话切换自动作废）。
    func commentModerationHost(
        controller: CommentModerationController,
        container: AppContainer
    ) -> some View {
        modifier(CommentModerationHostModifier(controller: controller, container: container))
    }

    /// 仅挂载共享举报面板（供 `UserProfileScreen` 复用唯一 `ModerationReportSheet`，保留主页自有的乐观绝交状态）。
    func moderationReportSheet(
        controller: CommentModerationController,
        container: AppContainer
    ) -> some View {
        modifier(ModerationReportSheetHostModifier(controller: controller, container: container))
    }
}
