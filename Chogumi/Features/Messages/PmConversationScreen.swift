import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 站内短信会话页（支持已知会话 ID、自定义用户名新建/续聊与只读会话）：
/// - 顶栏居中对方身份胶囊（具备主页身份时可点击进入对方主页）+ 右上角纯图标菜单；
/// - 气泡流按 10 分钟连续归组与多主题线分组，我方气泡采用已定案的「主题蓝实底」配高对比 `onAccent` 富文本；
/// - 底部 `.safeAreaBar(edge: .bottom)` 在可回复会话下呈现浮动液态玻璃回复坞，在只读会话下呈现只读提示条。
struct PmConversationScreen: View {
    let target: PmChatTarget
    let container: AppContainer
    let navigation: MessagesNavigationActions

    @State private var model: PmConversationViewModel
    @State private var isSmileyPickerOpen = false
    @State private var isExpandedComposerPresented = false
    @FocusState private var isComposerFocused: Bool
    @Namespace private var composerSheetNamespace

    @Environment(\.chogumiAppTime) private var appTime
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var expandComposerSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "pmConversation", id: "expandComposer")
    }

    init(
        target: PmChatTarget,
        container: AppContainer,
        navigation: MessagesNavigationActions = .noop
    ) {
        self.target = target
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: PmConversationViewModel(target: target, container: container))
    }

    #if DEBUG
    init(
        previewModel: PmConversationViewModel,
        navigation: MessagesNavigationActions = .noop
    ) {
        self.target = previewModel.target
        self.container = previewModel.container
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
    }
    #endif

    private var nowMillis: Int64 {
        appTime?.nowMillis ?? container.appTime.nowMillis
    }

    private var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

    var body: some View {
        ZStack {
            #if DEBUG
            if model.isPreviewFixture {
                authenticatedContent
            } else {
                sessionRoutedContent
            }
            #else
            sessionRoutedContent
            #endif
        }
        .navigationTitle(Text(verbatim: model.fallbackPeerTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                peerHeaderChip
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItem(placement: .topBarTrailing) {
                moreMenuButton
            }
        }
        .safeAreaBar(edge: .bottom) {
            if model.canCompose {
                VStack(spacing: 0) {
                    composerDock
                        .padding(.horizontal, ChogumiSpacing.sm)
                        .padding(.vertical, ChogumiSpacing.xs)

                    ChogumiSmileyPicker(
                        height: SmileyPickerLayoutMetrics.minPanelHeight,
                        isDisabled: model.isSending || !isSmileyPickerOpen
                    ) { code in
                        model.draftBody += smileyTextOf(code)
                    }
                    .opacity(isSmileyPickerOpen ? 1 : 0)
                    .frame(
                        height: isSmileyPickerOpen ? SmileyPickerLayoutMetrics.minPanelHeight : 0,
                        alignment: .top
                    )
                    .clipped()
                    .allowsHitTesting(isSmileyPickerOpen)
                    .accessibilityHidden(!isSmileyPickerOpen)
                }
            } else if model.isReadOnlyConversation {
                ChogumiPmReadOnlyNoticeBar()
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, ChogumiSpacing.xs)
            }
        }
        .onChange(of: model.canCompose) { _, canCompose in
            if !canCompose {
                isComposerFocused = false
                isSmileyPickerOpen = false
                isExpandedComposerPresented = false
            }
        }
        .onChange(of: isComposerFocused) { _, focused in
            if focused, isSmileyPickerOpen {
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                    isSmileyPickerOpen = false
                }
            }
        }
        .sheet(isPresented: $isExpandedComposerPresented) {
            ChogumiComposerSheet(
                navigationTitle: model.isNewTopicMode ? "开启新短信主题" : "编辑站内短信",
                titleMode: model.showsTitleField ? .optional(placeholder: "主题标题（选填）") : .none,
                titleText: $model.draftTitle,
                sourceText: $model.draftBody,
                placeholder: "输入站内短信…支持 BBCode 与 Bangumi 表情",
                maxBodyLength: PmComposeConstraints.maxBodyLength,
                readingTextSize: readingTextSize,
                isSending: model.isSending,
                failureNotices: container.failureNotices,
                onCancel: {
                    isExpandedComposerPresented = false
                },
                onSubmit: {
                    model.send {
                        isExpandedComposerPresented = false
                    }
                }
            )
            .chogumiComposerSheetPresentation()
            .environment(\.chogumiImageProvider, container.imageDataProvider)
            .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
            .preferredColorScheme(container.preferredColorScheme)
            .tint(ChogumiColors.accent)
            .chogumiAnchoredSheetTransition(
                sourceID: expandComposerSourceID,
                in: composerSheetNamespace
            )
        }
        .task(id: target) {
            model.startIfNeeded()
        }
        .onChange(of: container.accountSession) { previous, current in
            if let current, current.isAuthenticated, previous?.userId == current.userId {
                model.renewSession()
            } else {
                model.handleSessionChange()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                model.flushDraftBeforeLeaving()
            }
        }
        .onDisappear {
            model.flushDraftBeforeLeaving()
        }
    }

    @ViewBuilder
    private var sessionRoutedContent: some View {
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
                            title: "查看站内短信",
                            message: "登录 bgm.tv 账号后即可阅读和回复站内私信。",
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
            authenticatedContent
        }
    }

    // MARK: - 顶栏对方胶囊与更多菜单

    @ViewBuilder
    private var peerHeaderChip: some View {
        let peerKey = model.peerUserKey
        if let peerKey {
            Button {
                navigation.onOpenUser(peerKey)
            } label: {
                HStack(spacing: ChogumiSpacing.xs) {
                    if let peer = model.resolvedPeer {
                        MonoCircularAvatarView(
                            rawURL: peer.avatarURL,
                            name: peer.displayName,
                            seed: peer.id,
                            size: InboxLayoutMetrics.pmPeerNavAvatarSize,
                            quality: .auto
                        )
                    } else {
                        Image(systemName: "person.circle")
                            .font(ChogumiTypography.navigationTitle)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .accessibilityHidden(true)
                    }

                    Text(verbatim: model.fallbackPeerTitle)
                        .font(ChogumiTypography.navigationTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(model.fallbackPeerTitle)，轻点查看对方主页"))
        } else if let peer = model.resolvedPeer {
            HStack(spacing: ChogumiSpacing.xs) {
                MonoCircularAvatarView(
                    rawURL: peer.avatarURL,
                    name: peer.displayName,
                    seed: peer.id,
                    size: InboxLayoutMetrics.pmPeerNavAvatarSize,
                    quality: .auto
                )

                Text(verbatim: model.fallbackPeerTitle)
                    .font(ChogumiTypography.navigationTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(verbatim: model.fallbackPeerTitle)
                .font(ChogumiTypography.navigationTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)
        }
    }

    private var moreMenuButton: some View {
        Menu {
            Button {
                Task { await model.refresh() }
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "刷新会话")
                } icon: {
                    Image(systemName: "arrow.clockwise")
                }
            }

            if model.canCompose, model.currentConversation != nil {
                Button {
                    model.toggleNewTopicMode()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: model.isNewTopicMode ? "取消新主题" : "发起新主题")
                    } icon: {
                        Image(systemName: "plus.bubble")
                    }
                }
                .disabled(model.isSending)
            }

            if let peerKey = model.peerUserKey {
                Button {
                    navigation.onOpenUser(peerKey)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "查看对方主页")
                    } icon: {
                        Image(systemName: "person.circle")
                    }
                }
            }

            Divider()

            Button {
                openExternal(model.webURL)
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "在浏览器中打开")
                } icon: {
                    Image(systemName: "safari")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(ChogumiColors.inkPrimary)
        }
        .accessibilityLabel(Text(verbatim: "会话更多操作"))
    }

    // MARK: - 对话内容区

    @ViewBuilder
    private var authenticatedContent: some View {
        switch model.chatLoad {
        case .pending:
            conversationSkeleton

        case .failed(let failure):
            if failure == .rejected(.webLoginRequired) {
                WebSessionRecoveryStage(container: container) {
                    openExternal(model.webURL)
                }
            } else {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retry() }
                    )
                }
            }

        case .ready(let maybeChat, _):
            if let chat = maybeChat {
                if let conversation = chat.conversation {
                    if !conversation.messages.isEmpty {
                        messageStreamView(peer: chat.peer, rows: model.timelineRows)
                    } else if model.canCompose {
                        emptyConversationStage(peer: chat.peer)
                    } else {
                        emptyMessagesStage
                    }
                } else if model.canCompose {
                    emptyConversationStage(peer: chat.peer)
                } else {
                    emptyMessagesStage
                }
            } else {
                emptyMessagesStage
            }
        }
    }

    private var emptyMessagesStage: some View {
        PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
            PageStatusView(
                state: PageState<Never>.empty(
                    PageStateCopy(
                        title: "这个会话里没有短信了",
                        message: "该会话中的短信已全部移除。",
                        wireframeStyle: .list
                    )
                )
            )
        }
    }

    private func emptyConversationStage(peer: UserBo) -> some View {
        PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
            VStack(spacing: ChogumiSpacing.md) {
                MonoCircularAvatarView(
                    rawURL: peer.avatarURL,
                    name: peer.displayName,
                    seed: peer.id,
                    size: 64,
                    quality: .auto
                )

                VStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: peer.displayName)
                        .font(ChogumiTypography.pageTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    if !peer.username.isEmpty {
                        Text(verbatim: "@\(peer.username)")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }

                    Text(verbatim: "在下方输入内容，向对方发送第一封站内短信。")
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, ChogumiSpacing.xs)
                }
                .frame(maxWidth: ChogumiControlMetrics.stateCopyMaxWidth)
            }
        }
    }

    private func messageStreamView(peer: UserBo, rows: [PmTimelineRow]) -> some View {
        GeometryReader { proxy in
            let containerWidth = proxy.size.width

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            let prevRow = index > 0 ? rows[index - 1] : nil
                            let topGap = topSpacing(for: row, after: prevRow)

                            Group {
                                switch row {
                                case .topic(let thread, _):
                                    topicDividerPill(thread: thread)
                                case .bubble(let message, let startsRun, let endsRun):
                                    bubbleRow(
                                        message: message,
                                        peer: peer,
                                        startsRun: startsRun,
                                        endsRun: endsRun,
                                        maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(
                                            containerWidth: containerWidth,
                                            mine: message.mine
                                        )
                                    )
                                }
                            }
                            .padding(.top, topGap)
                            .id(row.id)
                        }

                        Color.clear
                            .frame(width: 1, height: ChogumiSpacing.sm)
                            .id("pm-stream-bottom")
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.top, ChogumiSpacing.sm)
                    .padding(.bottom, ChogumiSpacing.xs)
                }
                .defaultScrollAnchor(.bottom)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    await model.refresh()
                }
                .chogumiCanvasBackground()
                .onChange(of: model.scrollToBottomToken) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) {
                        scrollProxy.scrollTo("pm-stream-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    private func topSpacing(for row: PmTimelineRow, after previous: PmTimelineRow?) -> CGFloat {
        guard let previous else { return 0 }
        switch (previous, row) {
        case (_, .topic):
            return ChogumiSpacing.lg
        case (.topic, .bubble):
            return ChogumiSpacing.sm
        case (.bubble, .bubble(_, let startsRun, _)):
            return startsRun ? InboxLayoutMetrics.pmDifferentRunGap : InboxLayoutMetrics.pmSameRunGap
        }
    }

    @ViewBuilder
    private func topicDividerPill(thread: PmThread) -> some View {
        if model.canCompose {
            let isSelected = model.selectedThreadId == thread.id && !model.isNewTopicMode
            Button {
                model.selectReplyThread(thread.id)
            } label: {
                topicDividerLabel(thread: thread, isSelected: isSelected)
            }
            .buttonStyle(.plain)
            .disabled(model.isSending)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityLabel(Text(verbatim: "主题 \(thread.title)，轻点切换为回复目标"))
        } else {
            topicDividerLabel(thread: thread, isSelected: false)
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: "主题 \(thread.title)"))
        }
    }

    private func topicDividerLabel(thread: PmThread, isSelected: Bool) -> some View {
        HStack(spacing: ChogumiSpacing.xxs) {
            Image(systemName: "number")
                .font(ChogumiTypography.badge.weight(.semibold))
                .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                .accessibilityHidden(true)

            Text(verbatim: thread.title)
                .font(ChogumiTypography.badge.weight(.semibold))
                .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(isSelected ? ChogumiColors.accentSoft : ChogumiColors.surface)
                .strokeBorder(
                    isSelected ? ChogumiColors.accent.opacity(0.32) : ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .contentShape(.capsule)
    }

    private func peerBubbleAvatar(peer: UserBo) -> some View {
        MonoCircularAvatarView(
            rawURL: peer.avatarURL,
            name: peer.displayName,
            seed: peer.id,
            size: InboxLayoutMetrics.pmBubbleAvatarSize,
            quality: .auto
        )
    }

    private func bubbleRow(
        message: PmMessage,
        peer: UserBo,
        startsRun: Bool,
        endsRun: Bool,
        maxBubbleWidth: CGFloat
    ) -> some View {
        let radii = PmBubbleCornerRadii.resolve(mine: message.mine, startsRun: startsRun, endsRun: endsRun)
        let bubbleShape = UnevenRoundedRectangle(
            cornerRadii: radii.rectangleCornerRadii,
            style: .continuous
        )
        let timeText = endsRun
            ? ChogumiTextFormatting.relativeTimeText(
                millis: message.sentAtMillis,
                nowMillis: nowMillis,
                timeZone: BangumiSite.displayTimeZone
            )
            : ""

        return VStack(alignment: message.mine ? .trailing : .leading, spacing: ChogumiSpacing.xxs) {
            HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                if message.mine {
                    Spacer(minLength: ChogumiSpacing.xxl)
                } else {
                    if endsRun {
                        if let peerKey = model.peerUserKey {
                            Button {
                                navigation.onOpenUser(peerKey)
                            } label: {
                                peerBubbleAvatar(peer: peer)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: "查看 \(peer.displayName) 主页"))
                        } else {
                            peerBubbleAvatar(peer: peer)
                                .accessibilityHidden(true)
                        }
                    } else {
                        Color.clear
                            .frame(width: InboxLayoutMetrics.pmBubbleAvatarSize, height: 1)
                            .accessibilityHidden(true)
                    }
                }

                let maxBubbleContentWidth = max(
                    1,
                    maxBubbleWidth - InboxLayoutMetrics.pmBubbleHorizontalPadding * 2
                )
                PmBubbleMaxWidthLayout(maxWidth: maxBubbleWidth) {
                    BBCodeView(
                        source: message.body,
                        contentKey: "pm:\(message.id)",
                        textSize: readingTextSize,
                        readingRole: .compact,
                        foregroundColor: message.mine ? ChogumiColors.onAccent : nil,
                        linkColor: message.mine ? ChogumiColors.onAccent : nil,
                        expandsToFullWidth: false,
                        measuredWidth: maxBubbleContentWidth,
                        onRoute: navigation.onOpenRoute,
                        onOpenExternalURL: openExternal
                    )
                    .padding(.horizontal, InboxLayoutMetrics.pmBubbleHorizontalPadding)
                    .padding(.vertical, InboxLayoutMetrics.pmBubbleVerticalPadding)
                }
                .background {
                    if message.mine {
                        bubbleShape
                            .fill(ChogumiColors.accent)
                    } else {
                        bubbleShape
                            .fill(ChogumiColors.surface)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    }
                }
                .contentShape(bubbleShape)
                .contextMenu {
                    if model.canCompose {
                        Button {
                            model.selectReplyThread(message.threadId)
                            isComposerFocused = true
                        } label: {
                            SwiftUI.Label {
                                Text(verbatim: "回复此主题")
                            } icon: {
                                Image(systemName: "arrowshape.turn.up.left")
                            }
                        }
                        .disabled(model.isSending)
                    }

                    Button {
                        copyMessageBody(message.body)
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "复制正文")
                        } icon: {
                            Image(systemName: "doc.on.doc")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        model.pendingEraseMessage = message
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "删除此条短信")
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                }
                .confirmationDialog(
                    "删除这条短信？",
                    isPresented: Binding(
                        get: { model.pendingEraseMessage?.id == message.id },
                        set: { presented in
                            if !presented, model.pendingEraseMessage?.id == message.id {
                                model.pendingEraseMessage = nil
                            }
                        }
                    ),
                    titleVisibility: .visible
                ) {
                    Button("删除", role: .destructive) {
                        model.confirmErase {
                            navigation.onPop()
                        }
                    }
                    Button("取消", role: .cancel) {
                        model.pendingEraseMessage = nil
                    }
                } message: {
                    Text(verbatim: "仅从你的短信记录中删除，对方一侧的记录不受影响。")
                }

                if !message.mine {
                    Spacer(minLength: ChogumiSpacing.xxl)
                }
            }

            if endsRun, !timeText.isEmpty {
                Text(verbatim: timeText)
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .padding(.leading, message.mine ? 0 : InboxLayoutMetrics.pmBubbleAvatarSize + ChogumiSpacing.xs)
                    .padding(.trailing, message.mine ? ChogumiSpacing.xxs : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
    }

    // MARK: - 底部液态玻璃回复坞

    private var composerDock: some View {
        let dockShape = ChogumiCornerShape(radius: ChogumiRadius.xxl)
        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            if let replyTarget = model.activeReplyTarget {
                composerContextHeader(replyTarget: replyTarget)
            }

            if model.showsTitleField {
                TextField(
                    "",
                    text: $model.draftTitle,
                    prompt: Text(verbatim: "主题标题（选填）").foregroundStyle(ChogumiColors.inkTertiary)
                )
                .font(ChogumiTypography.body.weight(.medium))
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)
                .disabled(model.isSending)
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.vertical, ChogumiSpacing.xs)
                .background(
                    ChogumiCornerShape(radius: ChogumiRadius.md)
                        .fill(ChogumiColors.surface.opacity(0.75))
                )
            }

            HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                Button(action: toggleSmileyPicker) {
                    Image(systemName: isSmileyPickerOpen ? "keyboard" : "face.smiling")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(isSmileyPickerOpen ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                        .frame(
                            width: InboxLayoutMetrics.pmComposerSendOrbSize,
                            height: InboxLayoutMetrics.pmComposerSendOrbSize
                        )
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(model.isSending)
                .accessibilityLabel(Text(verbatim: isSmileyPickerOpen ? "切换回键盘" : "打开表情面板"))

                TextField(
                    "",
                    text: $model.draftBody,
                    prompt: Text(verbatim: "输入站内短信…").foregroundStyle(ChogumiColors.inkTertiary),
                    axis: .vertical
                )
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1...5)
                .disabled(model.isSending)
                .focused($isComposerFocused)
                .frame(minHeight: InboxLayoutMetrics.pmComposerFieldMinHeight)

                Button {
                    isComposerFocused = false
                    withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                        isSmileyPickerOpen = false
                    }
                    isExpandedComposerPresented = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(width: 30, height: InboxLayoutMetrics.pmComposerSendOrbSize)
                        .chogumiZoomSource(
                            id: expandComposerSourceID,
                            in: composerSheetNamespace,
                            cornerRadius: ChogumiRadius.sm
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(model.isSending)
                .accessibilityLabel(Text(verbatim: "展开完整 BBCode 编辑器"))

                sendOrbButton
            }

            if model.trimmedBodyLength >= 850 {
                HStack {
                    Spacer(minLength: 0)
                    Text(verbatim: "\(String(model.trimmedBodyLength)) / \(String(PmComposeConstraints.maxBodyLength))")
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(model.isOverBodyLimit ? ChogumiColors.danger : ChogumiColors.inkTertiary)
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xs)
        .glassEffect(.regular, in: dockShape)
    }

    @ViewBuilder
    private func composerContextHeader(replyTarget: PmReplyTarget) -> some View {
        let hasConversation = model.currentConversation != nil
        if hasConversation || !replyTarget.threadTitle.isEmpty {
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: model.isNewTopicMode ? "plus.bubble" : "number")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.accent)
                    .accessibilityHidden(true)

                Text(verbatim: model.isNewTopicMode
                    ? "开启新主题"
                    : (replyTarget.threadTitle.isEmpty ? "回复当前会话" : "回复 \(replyTarget.threadTitle)")
                )
                .font(ChogumiTypography.badge.weight(.medium))
                .foregroundStyle(ChogumiColors.inkSecondary)
                .lineLimit(1)

                Spacer(minLength: ChogumiSpacing.xs)

                if hasConversation {
                    Button {
                        model.toggleNewTopicMode()
                    } label: {
                        Image(systemName: model.isNewTopicMode ? "xmark.circle.fill" : "plus.bubble")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSending)
                    .accessibilityLabel(Text(verbatim: model.isNewTopicMode ? "取消新主题" : "开启新主题"))
                }
            }
            .padding(.horizontal, ChogumiSpacing.xs)
        }
    }

    private var sendOrbButton: some View {
        Button {
            model.send()
        } label: {
            Group {
                if model.isSending {
                    ProgressView()
                        .controlSize(.small)
                        .tint(ChogumiColors.onAccent)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(.callout, design: .default, weight: .bold))
                        .foregroundStyle(ChogumiColors.onAccent)
                }
            }
            .frame(
                width: InboxLayoutMetrics.pmComposerSendOrbSize,
                height: InboxLayoutMetrics.pmComposerSendOrbSize
            )
            .background(ChogumiColors.accent, in: .circle)
            .opacity(model.canSend || model.isSending ? 1.0 : 0.34)
        }
        .buttonStyle(.plain)
        .disabled(!model.canSend)
        .accessibilityLabel(Text(verbatim: "发送短信"))
    }

    // MARK: - 骨架屏与辅助

    private var conversationSkeleton: some View {
        ScrollView(.vertical) {
            VStack(spacing: ChogumiSpacing.md) {
                HStack {
                    Capsule().fill(ChogumiColors.skeletonFill).frame(width: 196, height: 42)
                    Spacer()
                }
                HStack {
                    Spacer()
                    Capsule().fill(ChogumiColors.skeletonFill).frame(width: 164, height: 42)
                }
                HStack {
                    Capsule().fill(ChogumiColors.skeletonFill).frame(width: 224, height: 64)
                    Spacer()
                }
            }
            .padding(ChogumiSpacing.md)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }

    private func toggleSmileyPicker() {
        let animation = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
        if isSmileyPickerOpen {
            withAnimation(animation) {
                isSmileyPickerOpen = false
            }
            isComposerFocused = true
        } else {
            isComposerFocused = false
            withAnimation(animation) {
                isSmileyPickerOpen = true
            }
        }
    }

    private func copyMessageBody(_ body: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = copyTextOf(body)
        #endif
    }

    private func openExternal(_ url: URL) {
        if let custom = navigation.onOpenExternalURL {
            custom(url)
        } else {
            openURL(url)
        }
    }
}

#if DEBUG
@MainActor
private func makeReadOnlyPmPreview(colorScheme: ColorScheme) -> some View {
    let container = AppContainer()
    let peer = UserBo(id: 0, username: "", nickname: "系统通知")
    let t1 = PmThread(id: 901, title: "维基修订审核结果")
    let t2 = PmThread(id: 902, title: "账号安全提醒")
    let now = container.appTime.nowMillis
    let conv = PmConversation(
        id: 900,
        peer: peer,
        threads: [t1, t2],
        messages: [
            PmMessage(
                id: 1,
                threadId: 901,
                mine: false,
                body: "你提交的条目资料修订已通过维基管理员审核并生效，感谢协助维护番组资料库。",
                sentAtMillis: now - 7200_000
            ),
            PmMessage(
                id: 2,
                threadId: 902,
                mine: false,
                body: "检测到你的账号在新设备上完成登录，如非本人操作请前往网页端修改密码。",
                sentAtMillis: now - 1800_000
            ),
        ],
        replyReceiver: nil,
        replyThreadId: nil
    )
    return NavigationStack {
        PmConversationScreen(previewModel: .makePreview(peer: peer, conversation: conv, container: container))
    }
    .preferredColorScheme(colorScheme)
}

#Preview("PM Conversation Dark") {
    let container = AppContainer()
    let peer = UserBo(id: 42, username: "sayo", nickname: "月咏小夜")
    let t1 = PmThread(id: 1, title: "秋季新番推荐")
    let t2 = PmThread(id: 2, title: "周末线下交流")
    let now = container.appTime.nowMillis
    let conv = PmConversation(
        id: 100,
        peer: peer,
        threads: [t1, t2],
        messages: [
            PmMessage(id: 1, threadId: 1, mine: false, body: "这季原创番你看哪几部了？", sentAtMillis: now - 3600_000),
            PmMessage(id: 2, threadId: 1, mine: false, body: "感觉制作水准比上季稳好多。", sentAtMillis: now - 3540_000),
            PmMessage(id: 3, threadId: 1, mine: true, body: "追了三部，分镜和节奏都在线！", sentAtMillis: now - 3400_000),
            PmMessage(id: 4, threadId: 1, mine: true, body: "详情见 [url=https://bgm.tv/subject/265]这里[/url]", sentAtMillis: now - 3360_000),
            PmMessage(id: 5, threadId: 2, mine: false, body: "周六下午三点老地方见？", sentAtMillis: now - 600_000),
            PmMessage(id: 6, threadId: 2, mine: true, body: "没问题，到时候见。", sentAtMillis: now - 120_000),
        ],
        replyReceiver: "sayo",
        replyThreadId: 2
    )
    NavigationStack {
        PmConversationScreen(previewModel: .makePreview(peer: peer, conversation: conv, container: container))
    }
    .preferredColorScheme(.dark)
}

#Preview("PM Read-Only Light") {
    makeReadOnlyPmPreview(colorScheme: .light)
}

#Preview("PM Read-Only Dark") {
    makeReadOnlyPmPreview(colorScheme: .dark)
}
#endif
