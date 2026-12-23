import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

struct DollarsScreen: View {
    let container: AppContainer
    let navigation: MessagesNavigationActions
    @State private var model: DollarsViewModel
    @State private var retry = 0
    @State private var smileys = false
    @FocusState private var focused: Bool
    @Environment(\.chogumiAppTime) private var appTime
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.chogumiLoginGate) private var loginGate

    init(container: AppContainer, navigation: MessagesNavigationActions) {
        self.container = container
        self.navigation = navigation
        _model = State(initialValue: DollarsViewModel(container: container))
    }

    var body: some View {
        Group {
            switch container.sessionState {
            case .initializing:
                ProgressView()
            case .initializationError:
                PageStatusView(state: resolvePageFailure(from: .storage) as PageState<Never>) {
                    Task { await container.retrySessionInitialization() }
                }
            case .unauthenticated:
                PageStatusView(state: PageState<Never>.unauthenticated(
                    PageStateCopy(title: "Dollars", message: "登录后即可加入公共聊天室。", primaryActionTitle: SignInPrompt.defaultActionTitle)
                ), onPrimaryAction: { container.requestLogin() })
            case .authenticated:
                room
                    .task(id: scenePhase) {
                        if scenePhase == .active { await model.watch() }
                    }
                    .id(retry)
            }
        }
        .chogumiCanvasBackground()
        .navigationTitle("Dollars")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Dollars").font(ChogumiTypography.navigationTitle)
                    MetaText(["公共聊天室", "所有人可见"], font: ChogumiTypography.badge)
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .safeAreaBar(edge: .bottom) {
            if model.history.valueOrNil != nil {
                composer
            }
        }
    }

    @ViewBuilder
    private var room: some View {
        switch model.history {
        case .pending:
            ProgressView()
        case .failed(.rejected(.webLoginRequired)):
            WebSessionRecoveryStage(container: container) {
                navigation.openExternal(BgmWeb.dollarsURL, fallback: openURL)
            }
        case .failed(let failure):
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { retry += 1 }
                )
            }
        case .ready(let history, _):
            if history.messages.isEmpty {
                PageStatusView(state: PageState<Never>.empty(
                    PageStateCopy(title: "还没有发言", message: "在下方输入第一条公开消息。")
                ))
            } else {
                DollarsStream(
                    messages: history.messages, sent: model.sent,
                    textSize: container.preferences?.readingTextSize ?? .standard,
                    navigation: navigation, nowMillis: appTime?.nowMillis ?? container.appTime.nowMillis
                ) { message in
                    guard !model.isSending else { return }
                    smileys = false
                    model.text = message.appendingMention(to: model.text)
                    focused = true
                }
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 0) {
            ChatComposerRow(
                text: $model.text, isSmileyPickerOpen: $smileys, focus: $focused,
                prompt: "公开发言…", sendLabel: "发送公开消息", isSending: model.isSending,
                canSend: model.canSend, send: { loginGate.run { model.send() } }
            ) { EmptyView() }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .glassEffect(.regular, in: ChogumiCornerShape(radius: ChogumiRadius.xxl))
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            ChatSmileys(text: $model.text, isSmileyPickerOpen: smileys, isSending: model.isSending)
        }
    }
}

private struct DollarsStream: View {
    let messages: [DollarsMessage]
    let sent: Int
    let textSize: ReadingTextSize
    let navigation: MessagesNavigationActions
    let nowMillis: Int64
    let mention: (DollarsMessage) -> Void
    @State private var atBottom = true

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: ChogumiSpacing.md) {
                        ForEach(messages) { message in
                            row(message, width: geometry.size.width)
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.sm)
                }
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                .defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: Bool.self) { scroll in
                    scroll.visibleRect.maxY >= scroll.contentSize.height - ChogumiSpacing.md
                } action: { _, nearEnd in
                    atBottom = nearEnd
                }
                .onChange(of: messages.last?.id) { _, last in
                    if atBottom, let last { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onChange(of: sent) { _, _ in
                    if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private func row(_ message: DollarsMessage, width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
            if message.mine {
                Spacer(minLength: ChogumiSpacing.xxl)
            } else {
                DollarsAuthorAvatar(
                    message: message,
                    openProfile: { navigation.onOpenUser(message.userKey) },
                    insertMention: { mention(message) }
                )
            }

            VStack(alignment: message.mine ? .trailing : .leading, spacing: ChogumiSpacing.xxs) {
                HStack(spacing: ChogumiSpacing.xs) {
                    if !message.mine {
                        Text(verbatim: message.name)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                    Text(verbatim: ChogumiTextFormatting.relativeTimeText(
                        millis: message.timestamp * 1000, nowMillis: nowMillis, timeZone: BangumiSite.displayTimeZone
                    ))
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                }
                ChatBubble(
                    source: message.body, contentKey: nil, mine: message.mine,
                    startsRun: true, endsRun: true,
                    maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: width, mine: message.mine),
                    readingTextSize: textSize, navigation: navigation
                )
            }
            if !message.mine { Spacer(minLength: 0) }
        }
    }
}

private struct DollarsAuthorAvatar: View {
    let message: DollarsMessage
    let openProfile: () -> Void
    let insertMention: () -> Void
    @State private var lastLongPressNanos: UInt64 = 0

    private var avatar: some View {
        MonoCircularAvatarView(
            rawURL: message.avatar, name: message.name, seed: message.uid,
            size: InboxLayoutMetrics.pmBubbleAvatarSize, quality: .auto
        )
    }

    var body: some View {
        if message.userKey.isEmpty {
            avatar.accessibilityHidden(true)
        } else {
            Button {
                guard !ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                    lastLongPressNanos: lastLongPressNanos, nowNanos: CommitClock.nowNanos()
                ) else { return }
                openProfile()
            } label: {
                avatar.contentShape(Circle())
            }
            .buttonStyle(.plain)
            .chogumiScrollSafeLongPress(
                onBegan: { _ in
                    lastLongPressNanos = CommitClock.nowNanos()
                    insertMention()
                },
                onEnded: { lastLongPressNanos = CommitClock.nowNanos() }
            )
            .accessibilityLabel(Text(verbatim: "查看 \(message.name) 的主页"))
            .accessibilityAction(named: Text(verbatim: "提及 \(message.name)")) { insertMention() }
        }
    }
}
