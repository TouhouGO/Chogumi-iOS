import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

/// 统一消息中心（顶栏原生液态玻璃分段「通知 | 短信」）：
/// - 通知页：无卡片框行式列表 + 羽化分割线，点击单条即时标已读并直达楼层或对象主页；
/// - 短信页：收件箱会话列表 + 写新短信选收件人面板 + 无网页会话明确引导；
/// - 顶栏纯语义图标按钮，零纯文字按钮，不隐藏 `.principal` 标题位。
struct InboxScreen: View {
    let initialTab: InboxTab
    let container: AppContainer
    let navigation: MessagesNavigationActions

    @State private var model: InboxViewModel
    @State private var recipientPickerSourceID: ChogumiTransitionSourceID?
    @Namespace private var sheetTransitionNamespace

    @Environment(\.chogumiAppTime) private var appTime
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var composeSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "inbox", id: "compose")
    }

    init(
        initialTab: InboxTab,
        container: AppContainer,
        navigation: MessagesNavigationActions = .noop
    ) {
        self.initialTab = initialTab
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: InboxViewModel(initialTab: initialTab, container: container))
    }

    var body: some View {
        ZStack {
            switch container.sessionState {
            case .initializing:
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    ProgressView()
                }

            case .unauthenticated:
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: PageState<Never>.unauthenticated(
                            PageStateCopy(
                                title: "查看通知与短信",
                                message: "登录 bgm.tv 账号后即可查看社区回复提醒与站内私信。",
                                primaryActionTitle: SignInPrompt.defaultActionTitle
                            )
                        ),
                        onPrimaryAction: { container.requestLogin() }
                    )
                }

            case .initializationError:
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: resolvePageFailure(from: .storage) as PageState<Never>,
                        onPrimaryAction: {
                            Task { await container.retrySessionInitialization() }
                        }
                    )
                }

            case .authenticated:
                switch model.activeTab {
                case .notices:
                    noticesTabContent
                case .messages:
                    messagesTabContent
                }
            }
        }
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: model.activeTab.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(
                    "消息分类",
                    selection: $model.activeTab.animation(
                        ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                    )
                ) {
                    ForEach(InboxTab.allCases) { tab in
                        let unread = tab == .notices ? model.unreadNoticeCount : model.unreadMessageCount
                        Text(verbatim: tab.segmentedTitle(unreadCount: unread)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .chogumiNavigationSegmentedPicker(width: InboxLayoutMetrics.navSegmentedWidth)
            }
            .sharedBackgroundVisibility(.hidden)

            if container.isAuthenticated {
                if model.activeTab == .notices {
                    ToolbarItem(placement: .topBarTrailing) {
                        markAllNoticesButton
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            recipientPickerSourceID = composeSourceID
                            model.isRecipientPickerPresented = true
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .foregroundStyle(ChogumiColors.inkPrimary)
                        }
                        .accessibilityLabel(Text(verbatim: "写新短信"))
                    }
                    .chogumiSheetZoomSource(id: composeSourceID, in: sheetTransitionNamespace)

                    ToolbarItem(placement: .topBarTrailing) {
                        markAllMessagesButton
                    }
                }
            }
        }
        .sheet(
            isPresented: $model.isRecipientPickerPresented,
            onDismiss: {
                recipientPickerSourceID = nil
            }
        ) {
            PmRecipientPickerSheet(
                container: container,
                onSelectConversation: { conversationId in
                    model.isRecipientPickerPresented = false
                    navigation.onOpenPmConversation(conversationId)
                },
                onSelectPeer: { username, displayName in
                    model.isRecipientPickerPresented = false
                    navigation.onOpenPmPeer(username, displayName)
                }
            )
            .chogumiAnchoredSheetTransition(
                sourceID: recipientPickerSourceID,
                in: sheetTransitionNamespace
            )
        }
        .task {
            model.startIfNeeded()
        }
        .onAppear {
            model.handleReappear()
        }
        .onChange(of: container.accountSession) { previous, current in
            if let current, current.isAuthenticated, previous?.userId == current.userId {
                model.renewSession()
            } else {
                model.handleSessionChange()
            }
        }
    }

    // MARK: - 顶栏纯语义图标按钮

    private var markAllNoticesButton: some View {
        Button {
            model.markAllNoticesAsRead()
        } label: {
            if model.isMarkingAllNotices {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .opacity(model.canMarkAllNoticesRead ? 1.0 : 0.36)
            }
        }
        .disabled(!model.canMarkAllNoticesRead)
        .accessibilityLabel(Text(verbatim: "全部通知标为已读"))
    }

    private var markAllMessagesButton: some View {
        Button {
            model.markAllMessagesRead()
        } label: {
            if model.isMarkingAllMessages {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .opacity(model.canMarkAllMessagesRead ? 1.0 : 0.36)
            }
        }
        .disabled(!model.canMarkAllMessagesRead)
        .accessibilityLabel(Text(verbatim: "全部短信标为已读"))
    }

    // MARK: - 分页一：社区通知

    @ViewBuilder
    private var noticesTabContent: some View {
        switch model.noticesLoad {
        case .pending:
            noticesSkeletonList

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.refreshActiveTab() }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.retryNotices() }
                )
            }

        case .ready(let notices, _):
            if notices.isEmpty {
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.refreshActiveTab() }
                ) {
                    PageStatusView(
                        state: PageState<Never>.empty(
                            PageStateCopy(
                                title: "暂无社区通知",
                                message: "收到回复、提及或好友请求时会第一时间汇总到这里。",
                                wireframeStyle: .list
                            )
                        )
                    )
                }
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(notices.enumerated()), id: \.element.id) { index, notice in
                            noticeRow(notice)

                            if index < notices.count - 1 {
                                ChogumiFeatheredDivider(
                                    leadingInset: ChogumiSpacing.md + InboxLayoutMetrics.noticeAvatarSize + ChogumiSpacing.sm,
                                    trailingInset: ChogumiSpacing.md
                                )
                            }
                        }
                    }
                    .padding(.vertical, ChogumiSpacing.xs)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .refreshable {
                    await model.refreshActiveTab()
                }
                .chogumiCanvasBackground()
            }
        }
    }

    private var nowMillis: Int64 {
        appTime?.nowMillis ?? container.appTime.nowMillis
    }

    private func noticeRow(_ notice: NoticeBo) -> some View {
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: notice.createdAtMillis,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let targetTitle = NoticeDisplayPresentation.targetTitle(for: notice)
        let senderKey = notice.sender.userKey

        return HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
            Button {
                if !senderKey.isEmpty {
                    navigation.onOpenUser(senderKey)
                }
            } label: {
                MonoCircularAvatarView(
                    rawURL: notice.sender.avatar.isEmpty ? nil : notice.sender.avatar,
                    name: notice.sender.displayName,
                    seed: notice.sender.id,
                    size: InboxLayoutMetrics.noticeAvatarSize,
                    quality: .auto
                )
                .overlay(alignment: .topLeading) {
                    if notice.unread {
                        Circle()
                            .fill(ChogumiColors.accent)
                            .frame(
                                width: InboxLayoutMetrics.noticeUnreadDotSize,
                                height: InboxLayoutMetrics.noticeUnreadDotSize
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(ChogumiColors.canvas, lineWidth: 1.5)
                            }
                            .offset(x: -1, y: -1)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(senderKey.isEmpty)
            .accessibilityLabel(Text(verbatim: "查看 \(notice.sender.displayName) 主页"))

            Button {
                model.markRead(notice)
                if let route = notice.destinationRoute {
                    navigation.onOpenRoute(route)
                }
            } label: {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: notice.sender.displayName)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(notice.unread ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                            .lineLimit(1)

                        Spacer(minLength: ChogumiSpacing.xs)

                        if !timeText.isEmpty {
                            Text(verbatim: timeText)
                                .font(ChogumiTypography.meta.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .lineLimit(1)
                        }
                    }

                    Text(verbatim: notice.kind.actionLabel)
                        .font(ChogumiTypography.body)
                        .foregroundStyle(notice.unread ? ChogumiColors.inkSecondary : ChogumiColors.inkTertiary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let targetTitle {
                        Text(verbatim: "「\(targetTitle)」")
                            .font(ChogumiTypography.body.weight(notice.unread ? .medium : .regular))
                            .foregroundStyle(notice.unread ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                Text(verbatim: NoticeDisplayPresentation.accessibilitySummary(for: notice, timeText: timeText))
            )
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.sm)
    }

    private var noticesSkeletonList: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                        Circle()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: InboxLayoutMetrics.noticeAvatarSize,
                                height: InboxLayoutMetrics.noticeAvatarSize
                            )

                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(width: 112, height: 14)
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.75))
                                .frame(width: 210, height: 13)
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.55))
                                .frame(width: 164, height: 13)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.sm)

                    if index < 6 {
                        ChogumiFeatheredDivider(
                            leadingInset: ChogumiSpacing.md + InboxLayoutMetrics.noticeAvatarSize + ChogumiSpacing.sm,
                            trailingInset: ChogumiSpacing.md
                        )
                    }
                }
            }
            .padding(.vertical, ChogumiSpacing.xs)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }

    // MARK: - 分页二：站内短信

    @ViewBuilder
    private var messagesTabContent: some View {
        let list = model.conversationsList
        if let failure = list.error, list.items.isEmpty {
            pmFailureStage(failure: failure)
        } else if (list.isLoading || list.isRefreshing) && list.items.isEmpty {
            pmSkeletonList
        } else if list.isConfirmedEmpty {
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.refreshActiveTab() }
            ) {
                PageStatusView(
                    state: PageState<Never>.empty(
                        PageStateCopy(
                            title: "还没有站内短信",
                            message: "点击右上角撰写按钮即可给好友或其他班友发送站内私信。",
                            wireframeStyle: .list,
                            primaryActionTitle: "写新短信"
                        )
                    ),
                    onPrimaryAction: {
                        recipientPickerSourceID = nil
                        model.isRecipientPickerPresented = true
                    }
                )
            }
        } else {
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(list.items.enumerated()), id: \.element.id) { index, summary in
                        pmConversationRow(summary)

                        if index < list.items.count - 1 {
                            ChogumiFeatheredDivider(
                                leadingInset: ChogumiSpacing.md + InboxLayoutMetrics.pmRowAvatarSize + ChogumiSpacing.sm,
                                trailingInset: ChogumiSpacing.md
                            )
                        }
                    }

                    ChogumiPaginationFooter(list: list, buttonVariant: .surfacePill) {
                        model.loadMoreConversations()
                    }
                }
                .padding(.vertical, ChogumiSpacing.xs)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .refreshable {
                await model.refreshActiveTab()
            }
            .chogumiCanvasBackground()
        }
    }

    @ViewBuilder
    private func pmFailureStage(failure: Failure) -> some View {
        if failure == .rejected(.webLoginRequired) {
            WebSessionRecoveryStage(container: container) {
                openExternal(BgmWeb.pmInboxURL(page: 1))
            }
        } else {
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.refreshActiveTab() }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.retryConversations() }
                )
            }
        }
    }

    private func pmConversationRow(_ summary: PmConversationSummary) -> some View {
        let dateText = PmDateFormatting.formatCalendarDate(
            summary.date,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let unreadBadge = PmUnreadBadgeFormatting.compactText(summary.unread)
        let previewText = summary.preview.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            navigation.onOpenPmConversation(summary.id)
        } label: {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                MonoCircularAvatarView(
                    rawURL: summary.peer.avatarURL,
                    name: summary.peer.displayName,
                    seed: summary.peer.id,
                    size: InboxLayoutMetrics.pmRowAvatarSize,
                    quality: .auto
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: summary.peer.displayName)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        Spacer(minLength: ChogumiSpacing.xs)

                        if !dateText.isEmpty {
                            Text(verbatim: dateText)
                                .font(ChogumiTypography.meta.monospacedDigit())
                                .foregroundStyle(summary.unread > 0 ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                                .lineLimit(1)
                        }
                    }

                    HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: previewText.isEmpty ? "暂无预览内容" : previewText)
                            .font(ChogumiTypography.body)
                            .foregroundStyle(summary.unread > 0 ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if let unreadBadge {
                            Text(verbatim: unreadBadge)
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(ChogumiColors.onAccent)
                                .padding(.horizontal, 6)
                                .frame(minWidth: 20, minHeight: 20)
                                .background(ChogumiColors.accent, in: .capsule)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(verbatim: pmRowAccessibilityText(summary: summary, dateText: dateText, previewText: previewText))
        )
    }

    private var pmSkeletonList: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { index in
                    HStack(spacing: ChogumiSpacing.sm) {
                        Circle()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: InboxLayoutMetrics.pmRowAvatarSize,
                                height: InboxLayoutMetrics.pmRowAvatarSize
                            )

                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(width: 120, height: 15)
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.65))
                                .frame(width: 224, height: 13)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.sm)

                    if index < 5 {
                        ChogumiFeatheredDivider(
                            leadingInset: ChogumiSpacing.md + InboxLayoutMetrics.pmRowAvatarSize + ChogumiSpacing.sm,
                            trailingInset: ChogumiSpacing.md
                        )
                    }
                }
            }
            .padding(.vertical, ChogumiSpacing.xs)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }

    private func pmRowAccessibilityText(
        summary: PmConversationSummary,
        dateText: String,
        previewText: String
    ) -> String {
        var parts = [summary.peer.displayName]
        if summary.unread > 0 {
            parts.append("\(String(summary.unread)) 条未读")
        }
        if !previewText.isEmpty {
            parts.append(previewText)
        }
        if !dateText.isEmpty {
            parts.append(dateText)
        }
        return parts.joined(separator: "，")
    }

    private func openExternal(_ url: URL) {
        if let custom = navigation.onOpenExternalURL {
            custom(url)
        } else {
            openURL(url)
        }
    }
}
