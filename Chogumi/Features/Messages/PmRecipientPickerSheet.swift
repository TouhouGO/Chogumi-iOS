import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import SwiftUI

/// 写新短信选收件人状态机（复用安卓 `PmRecipientsViewModel`：最近联系人与好友各自加载与独立重试，实时跟随绝交名单）。
@Observable
@MainActor
final class PmRecipientPickerViewModel {
    let container: AppContainer

    var query = ""
    private(set) var recentLoad: Load<[PmConversationSummary]> = .pending
    private(set) var friendsLoad: Load<[UserBo]> = .pending
    private(set) var blocked: BlockedUsers = .none

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var recentTask: Task<Void, Never>?
    @ObservationIgnored private var friendsTask: Task<Void, Never>?
    @ObservationIgnored private var blockedTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        cancelAllTasks()
    }

    var viewerId: Int? {
        if case .authenticated(let account) = container.sessionState {
            return account.userId
        }
        return nil
    }

    var viewerUsername: String? {
        if case .authenticated(let account) = container.sessionState {
            return account.username
        }
        return nil
    }

    var selection: PmRecipientSelection {
        PmRecipientFilter.filter(
            query: query,
            recent: recentLoad.valueOrNil ?? [],
            friends: friendsLoad.valueOrNil ?? [],
            blocked: blocked,
            viewerId: viewerId,
            viewerUsername: viewerUsername
        )
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        guard container.isAuthenticated else { return }
        observeBlocklist()
        loadRecent()
        loadFriends()
    }

    func handleSessionChange() {
        cancelAllTasks()
        query = ""
        recentLoad = .pending
        friendsLoad = .pending
        blocked = .none
        guard hasStarted, container.isAuthenticated else { return }
        observeBlocklist()
        loadRecent()
        loadFriends()
    }

    func loadRecent() {
        recentTask?.cancel()
        recentLoad = .pending
        let expectedState = container.sessionState
        let pmRepo = container.pmRepository
        recentTask = Task { [weak self] in
            do {
                let outcome = try await pmRepo.conversations(position: 0)
                guard let self,
                      !Task.isCancelled,
                      self.container.sessionState == expectedState else { return }
                switch outcome {
                case .success(let page):
                    self.recentLoad = .ready(page.items, fromCache: false)
                case .failed(let failure):
                    self.recentLoad = .failed(failure)
                }
            } catch {
                // 取消静默退出。
            }
        }
    }

    func loadFriends() {
        friendsTask?.cancel()
        friendsLoad = .pending
        let expectedState = container.sessionState
        let friendsRepo = container.friendsRepository
        friendsTask = Task { [weak self] in
            do {
                let outcome = try await friendsRepo.users()
                guard let self,
                      !Task.isCancelled,
                      self.container.sessionState == expectedState else { return }
                switch outcome {
                case .success(let users):
                    self.friendsLoad = .ready(users, fromCache: false)
                case .failed(let failure):
                    self.friendsLoad = .failed(failure)
                }
            } catch {
                // 取消静默退出。
            }
        }
    }

    private func observeBlocklist() {
        blockedTask?.cancel()
        let blocklist = container.blocklistRepository
        let expectedState = container.sessionState
        blockedTask = Task { [weak self] in
            for await next in blocklist.current() {
                guard !Task.isCancelled, let self else { break }
                guard self.container.sessionState == expectedState else { break }
                self.blocked = next
            }
        }
    }

    private func cancelAllTasks() {
        recentTask?.cancel()
        recentTask = nil
        friendsTask?.cancel()
        friendsTask = nil
        blockedTask?.cancel()
        blockedTask = nil
    }
}

/// 写新短信选收件人半屏/全屏原生 Sheet：支持最近联系人、好友去重列表与直接输入 `@username`。
struct PmRecipientPickerSheet: View {
    let container: AppContainer
    let onSelectConversation: @MainActor (Int) -> Void
    let onSelectPeer: @MainActor (String, String) -> Void

    @State private var model: PmRecipientPickerViewModel
    @Environment(\.dismiss) private var dismiss

    init(
        container: AppContainer,
        onSelectConversation: @escaping @MainActor (Int) -> Void,
        onSelectPeer: @escaping @MainActor (String, String) -> Void
    ) {
        self.container = container
        self.onSelectConversation = onSelectConversation
        self.onSelectPeer = onSelectPeer
        self._model = State(initialValue: PmRecipientPickerViewModel(container: container))
    }

    var body: some View {
        NavigationStack {
            contentBody
                .navigationTitle(Text(verbatim: "写新短信"))
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $model.query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(verbatim: "用户名或昵称")
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(ChogumiColors.inkPrimary)
                        }
                        .accessibilityLabel(Text(verbatim: "关闭"))
                    }
                }
        }
        .task {
            model.startIfNeeded()
        }
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        let selection = model.selection
        let isBothReadyEmpty = model.recentLoad.valueOrNil != nil
            && model.friendsLoad.valueOrNil != nil
            && selection.directUsername == nil
            && selection.recent.isEmpty
            && selection.friends.isEmpty

        if isBothReadyEmpty {
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: PageState<Never>.empty(
                        PageStateCopy(
                            title: model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "还没有联系人"
                                : "没有找到匹配用户",
                            message: model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "可在上方搜索框直接输入对方的 bgm.tv 用户名发起站内短信。"
                                : "试试输入完整的英文用户名或数字 UID 直接发起对话。",
                            wireframeStyle: .list
                        )
                    )
                )
            }
        } else {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                    if let direct = selection.directUsername {
                        directUsernameRow(username: direct)
                    }

                    recentSection(items: selection.recent)

                    friendsSection(items: selection.friends)
                }
                .padding(.vertical, ChogumiSpacing.sm)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
            .chogumiCanvasBackground()
        }
    }

    private func directUsernameRow(username: String) -> some View {
        Button {
            onSelectPeer(username, "@\(username)")
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: "envelope")
                    .font(ChogumiTypography.actionPrimary)
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: InboxLayoutMetrics.recipientAvatarSize,
                        height: InboxLayoutMetrics.recipientAvatarSize
                    )
                    .background(ChogumiColors.accentSoft, in: .circle)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "写给 @\(username)")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                    Text(verbatim: "按用户名查找并开启站内短信")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.xs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func recentSection(items: [PmConversationSummary]) -> some View {
        switch model.recentLoad {
        case .pending:
            sectionContainer(title: "最近联系人") {
                recipientSkeletonRows(count: 3)
            }

        case .failed(let failure):
            sectionContainer(title: "最近联系人") {
                sectionErrorRow(
                    message: failure == .rejected(.webLoginRequired)
                        ? "读取最近联系人需要网页会话，仍可在下方选择好友或输入用户名。"
                        : failure.userMessage,
                    showRetry: failure != .rejected(.webLoginRequired),
                    onRetry: { model.loadRecent() }
                )
            }

        case .ready:
            if !items.isEmpty {
                sectionContainer(title: "最近联系人") {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, summary in
                            Button {
                                onSelectConversation(summary.id)
                            } label: {
                                HStack(spacing: ChogumiSpacing.sm) {
                                    MonoCircularAvatarView(
                                        rawURL: summary.peer.avatarURL,
                                        name: summary.peer.displayName,
                                        seed: summary.peer.id,
                                        size: InboxLayoutMetrics.recipientAvatarSize,
                                        quality: .auto
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: summary.peer.displayName)
                                            .font(ChogumiTypography.cardTitle)
                                            .foregroundStyle(ChogumiColors.inkPrimary)
                                            .lineLimit(1)

                                        let preview = summary.preview.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !preview.isEmpty {
                                            Text(verbatim: preview)
                                                .font(ChogumiTypography.meta)
                                                .foregroundStyle(ChogumiColors.inkSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.horizontal, ChogumiSpacing.md)
                                .padding(.vertical, ChogumiSpacing.xs)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            if index < items.count - 1 {
                                ChogumiFeatheredDivider(
                                    leadingInset: ChogumiSpacing.md + InboxLayoutMetrics.recipientAvatarSize + ChogumiSpacing.sm,
                                    trailingInset: ChogumiSpacing.md
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func friendsSection(items: [UserBo]) -> some View {
        switch model.friendsLoad {
        case .pending:
            sectionContainer(title: "好友") {
                recipientSkeletonRows(count: 4)
            }

        case .failed(let failure):
            sectionContainer(title: "好友") {
                sectionErrorRow(
                    message: failure.userMessage,
                    showRetry: true,
                    onRetry: { model.loadFriends() }
                )
            }

        case .ready:
            if !items.isEmpty {
                sectionContainer(title: "好友") {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, user in
                            let key = userKeyOf(username: user.username, uid: user.id)
                            Button {
                                onSelectPeer(key, user.displayName)
                            } label: {
                                HStack(spacing: ChogumiSpacing.sm) {
                                    MonoCircularAvatarView(
                                        rawURL: user.avatarURL,
                                        name: user.displayName,
                                        seed: user.id,
                                        size: InboxLayoutMetrics.recipientAvatarSize,
                                        quality: .auto
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: user.displayName)
                                            .font(ChogumiTypography.cardTitle)
                                            .foregroundStyle(ChogumiColors.inkPrimary)
                                            .lineLimit(1)

                                        if !user.username.isEmpty {
                                            Text(verbatim: "@\(user.username)")
                                                .font(ChogumiTypography.meta)
                                                .foregroundStyle(ChogumiColors.inkSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.horizontal, ChogumiSpacing.md)
                                .padding(.vertical, ChogumiSpacing.xs)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)

                            if index < items.count - 1 {
                                ChogumiFeatheredDivider(
                                    leadingInset: ChogumiSpacing.md + InboxLayoutMetrics.recipientAvatarSize + ChogumiSpacing.sm,
                                    trailingInset: ChogumiSpacing.md
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private func sectionContainer<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: title)
                .font(ChogumiTypography.badge.weight(.semibold))
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.horizontal, ChogumiSpacing.md)

            content()
        }
    }

    private func sectionErrorRow(
        message: String,
        showRetry: Bool,
        onRetry: @escaping @MainActor () -> Void
    ) -> some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: message)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if showRetry {
                ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .surfacePill, action: onRetry)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.xs)
    }

    private func recipientSkeletonRows(count: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { _ in
                HStack(spacing: ChogumiSpacing.sm) {
                    Circle()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: InboxLayoutMetrics.recipientAvatarSize,
                            height: InboxLayoutMetrics.recipientAvatarSize
                        )
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: 108, height: 14)
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.65))
                            .frame(width: 72, height: 11)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.vertical, ChogumiSpacing.xs)
            }
        }
        .accessibilityHidden(true)
    }
}
