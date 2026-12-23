import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import PhotosUI
import SwiftUI

enum RoomPanel: String, Identifiable {
    case privacy, settings, search, authorize, actions, attach
    var id: String { rawValue }
}

struct DollarsScreen: View {
    let container: AppContainer
    let navigation: MessagesNavigationActions
    @State private var model: DollarsViewModel
    @State private var media = RoomMedia()
    @State private var picked: PhotosPickerItem?
    @State private var showPicker = false
    @State private var panel: RoomPanel?
    @State private var selected: DollarsMessage?
    @State private var retry = 0
    @State private var smileys = false
    @State private var atBottom = true
    @State private var target: String?
    @State private var previous: String?
    @State private var visible: String?
    @State private var marker: String?
    @State private var flash: String?
    @State private var restored = false
    @State private var recordingRequest = false
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.chogumiLoginGate) private var loginGate
    @Environment(\.chogumiAppTime) private var appTime
    @Environment(\.openURL) private var openURL

    init(container: AppContainer, navigation: MessagesNavigationActions) {
        self.container = container
        self.navigation = navigation
        _model = State(initialValue: DollarsViewModel(container: container))
    }

    var body: some View {
        access
            .chogumiCanvasBackground()
            .navigationTitle("Re:Dollars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Re:Dollars").font(ChogumiTypography.navigationTitle)
                        MetaText(["公共聊天室", "所有人可见"], font: ChogumiTypography.badge)
                    }
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("查找消息", systemImage: "magnifyingglass") { panel = .search }
                    Button("聊天室设置", systemImage: "ellipsis") { panel = .settings }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if model.history.valueOrNil != nil { composer }
            }
            .sheet(item: $panel) { presented in
                RoomSheet(
                    page: presented, model: model, selected: selected,
                    jump: jump, mention: mention, reply: reply,
                    pick: { showPicker = true }, record: { recordingRequest = true }
                )
            }
            .photosPicker(isPresented: $showPicker, selection: $picked, matching: .images)
            .task(id: picked) {
                if let picked { await media.load(picked); self.picked = nil }
            }
            .task(id: recordingRequest) {
                if recordingRequest { await media.record(); recordingRequest = false }
            }
            .onChange(of: model.notes.pending) { _, wire in if wire != nil { media.clear() } }
            .onChange(of: model.sent) { _, _ in media.clear() }
            .onChange(of: media.error) { _, message in
                if let message { container.failureNotices.post(failure: .badResponse, message: message); media.error = nil }
            }
            .onChange(of: scenePhase) { _, phase in if phase != .active { media.stop() } }
            .onDisappear {
                if restored { model.notes.anchor = atBottom ? nil : visible }
                media.clear()
            }
    }

    private struct WatchKey: Equatable {
        let phase: ScenePhase
        let service: Bool?
    }

    @ViewBuilder private var access: some View {
        switch container.sessionState {
        case .initializing: ProgressView()
        case .initializationError:
            PageStatusView(state: resolvePageFailure(from: .storage) as PageState<Never>) {
                Task { await container.retrySessionInitialization() }
            }
        case .unauthenticated:
            PageStatusView(state: PageState<Never>.unauthenticated(
                PageStateCopy(title: "Re:Dollars", message: "登录后即可加入公共聊天室。", primaryActionTitle: SignInPrompt.defaultActionTitle)
            ), onPrimaryAction: { container.requestLogin() })
        case .authenticated:
            room
                .task(id: WatchKey(phase: scenePhase, service: model.notes.enhanced)) {
                    if scenePhase == .active {
                        if model.notes.enhanced == nil { panel = .privacy; return }
                        await model.watch()
                    }
                }
                .id(retry)
        }
    }

    @ViewBuilder private var room: some View {
        switch model.history {
        case .pending: ProgressView()
        case .failed(.rejected(.webLoginRequired)):
            WebSessionRecoveryStage(container: container) {
                navigation.openExternal(BgmWeb.dollarsURL, fallback: openURL)
            }
        case .failed(let error):
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(state: resolvePageFailure(from: error) as PageState<Never>, onPrimaryAction: { retry += 1 })
            }
        case .ready(let history, _):
            let rows = model.rows
            if rows.isEmpty {
                PageStatusView(state: PageState<Never>.empty(PageStateCopy(title: "还没有发言", message: "在下方输入第一条公开消息。")))
            } else {
                stream(rows, history: history)
            }
        }
    }

    private func stream(_ rows: [DollarsMessage], history: DollarsHistory) -> some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: ChogumiSpacing.md) {
                        if model.connected && !history.oldestReached && rows.count < 2_000 {
                            Button("加载更早的消息") { model.refreshNow(older: true) }.disabled(model.busy)
                        }
                        ForEach(rows) { message in
                            VStack(spacing: ChogumiSpacing.sm) {
                                if marker == message.id {
                                    Text("以下是新消息").font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.accent)
                                }
                                row(message, width: geometry.size.width)
                            }
                            .id(message.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.sm)
                }
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                .defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollDismissesKeyboard(.interactively)
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.1) { ids in
                    if let last = ids.last { visible = last }
                }
                .onScrollPhaseChange { _, phase in
                    if restored && phase == .idle { model.notes.anchor = atBottom ? nil : visible }
                }
                .onScrollGeometryChange(for: Bool.self) { scroll in
                    scroll.visibleRect.maxY >= scroll.contentSize.height - ChogumiSpacing.md
                } action: { _, near in
                    atBottom = near
                    if near && restored {
                        model.notes.read = rows.last?.id
                        model.notes.anchor = nil
                    }
                }
                .onAppear {
                    guard !restored else { return }
                    restored = true
                    if let index = rows.firstIndex(where: { $0.id == model.notes.read }), index < rows.count - 1 {
                        marker = rows[index + 1].id
                    }
                    if let position = DollarsHistory.resume(in: rows, anchor: model.notes.anchor, read: model.notes.read) {
                        atBottom = false
                        proxy.scrollTo(position, anchor: .bottom)
                    } else {
                        model.notes.read = rows.last?.id
                    }
                }
                .onChange(of: rows.last?.id) { _, last in
                    if atBottom, let last { proxy.scrollTo(last, anchor: .bottom); model.notes.read = last }
                }
                .onChange(of: model.sent) { _, _ in
                    if let last = rows.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
                .onChange(of: target) { _, id in
                    if let id {
                        proxy.scrollTo(id, anchor: id == rows.last?.id ? .bottom : .center)
                        flash = id
                        target = nil
                    }
                }
                .task(id: flash) {
                    guard flash != nil else { return }
                    do { try await Task.sleep(for: .seconds(2)); flash = nil } catch { return }
                }
            }
        }
    }

    private func jump(_ message: DollarsMessage) {
        previous = visible ?? model.notes.read
        target = message.id
    }

    private func reply(_ message: DollarsMessage) {
        guard let id = message.roomID, model.connected else { return }
        model.notes.reply = id
        smileys = false
        focused = true
    }

    private func mention(_ message: DollarsMessage) {
        guard !model.isSending, message.uid > 0 else { return }
        smileys = false
        let text = model.notes.draft
        let prefix = text.replacingOccurrences(of: #"(?:^|(?<=\s))@[^@\s]*$"#, with: "", options: .regularExpression)
        model.notes.mentions[message.name] = message.uid
        model.notes.draft = message.appendingMention(to: prefix)
        focused = true
    }

    private func row(_ message: DollarsMessage, width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
            if message.mine {
                Spacer(minLength: ChogumiSpacing.xxl)
            } else {
                RoomAvatar(
                    message: message,
                    open: { navigation.onOpenUser(message.userKey) },
                    insertMention: { mention(message) }
                )
            }
            VStack(alignment: message.mine ? .trailing : .leading, spacing: ChogumiSpacing.xxs) {
                HStack(spacing: ChogumiSpacing.xs) {
                    if !message.mine {
                        Text(verbatim: message.name).font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.inkSecondary)
                    }
                    Text(verbatim: ChogumiTextFormatting.relativeTimeText(
                        millis: message.timestamp * 1000, nowMillis: (appTime ?? container.appTime).nowMillis,
                        timeZone: BangumiSite.displayTimeZone
                    )).font(ChogumiTypography.badge.monospacedDigit()).foregroundStyle(ChogumiColors.inkTertiary)
                    if model.notes.saved.contains(message.id) { Text("已收藏").font(ChogumiTypography.badge) }
                }
                if let ref = message.replyTo {
                    if let author = model.parent(ref) {
                        Button { jump(author) } label: {
                            Label("\(author.name)　\(author.preview)", systemImage: "arrowshape.turn.up.left")
                                .font(ChogumiTypography.meta).lineLimit(2).multilineTextAlignment(.leading)
                        }
                    } else {
                        Text("原消息暂不可用").font(ChogumiTypography.meta).foregroundStyle(.secondary)
                    }
                }
                ChatBubble(
                    source: message.displayBody.isEmpty ? "语音消息" : message.displayBody, contentKey: nil, mine: message.mine,
                    startsRun: true, endsRun: true,
                    maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: width, mine: message.mine),
                    readingTextSize: container.preferences?.readingTextSize ?? .standard, navigation: navigation
                )
                .overlay {
                    if flash == message.id || model.addressed(message) {
                        ChogumiCornerShape(radius: ChogumiRadius.md).stroke(ChogumiColors.accent)
                    }
                }
                .modifier(RoomSwipe(enabled: model.connected && message.roomID != nil, reply: { reply(message) }))
                .onTapGesture { selected = message; panel = .actions }
                .chogumiScrollSafeLongPress(onBegan: { _ in selected = message; panel = .actions }, onEnded: {})
                .accessibilityAction(named: Text("消息操作")) { selected = message; panel = .actions }
                if let id = message.subject {
                    RoomSubject(id: id, container: container) { navigation.onOpenRoute(.subject(id: id)) }
                }
                if let url = message.audioURL {
                    if media.unavailable == url {
                        Button("打开语音链接") { navigation.openExternal(url, fallback: openURL) }
                    } else {
                        let active = media.playing == url
                        Button(active ? (media.loading ? "取消加载" : "停止播放") : "播放语音",
                               systemImage: active ? "stop.fill" : "play.fill") {
                            media.toggle(url) { await model.voice(url) }
                        }.disabled(media.recording)
                    }
                }
                if !message.reactions.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            let groups = Dictionary(grouping: message.reactions.values, by: { $0 })
                            ForEach(groups.keys.sorted(), id: \.self) { emoji in
                                Button("\(emoji) \(groups[emoji]?.count ?? 0)") {
                                    if let id = message.roomID, model.authorized && model.connected { model.react(id, emoji: emoji) }
                                    else { selected = message; panel = .actions }
                                }
                                .buttonStyle(.bordered)
                                .tint(message.reactions[model.viewer] == emoji ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(message.mine ? .trailing : .leading, for: .alignment)
                }
            }
            if !message.mine { Spacer(minLength: 0) }
        }
    }

    private var composer: some View {
        @Bindable var model = model
        let usable = !model.isSending && !media.recording
        let ready = usable && model.notes.pending == nil && (!model.notes.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || media.bytes != nil)
        let canAttach = (media.bytes == nil || model.connected) && (model.notes.reply == nil || (model.connected && model.parent(model.notes.reply) != nil))
        return VStack(spacing: 0) {
            RoomStatus(model: model, media: media, atBottom: atBottom, previous: $previous, target: $target, jump: jump, mention: mention)
            ChatComposerRow(
                text: $model.notes.draft, isSmileyPickerOpen: $smileys, focus: $focused,
                prompt: "公开发言…", sendLabel: "发送公开消息", isSending: !usable,
                canSend: ready && canAttach, send: { loginGate.run { model.send(file: media.bytes, audio: media.audio) } }
            ) {
                Button("添加到消息", systemImage: "plus") { panel = .attach }
                    .labelStyle(.iconOnly).disabled(!usable)
            }
            .padding(.horizontal, ChogumiSpacing.sm).padding(.vertical, ChogumiSpacing.xs)
            .glassEffect(.regular, in: ChogumiCornerShape(radius: ChogumiRadius.xxl))
            .padding(.horizontal, ChogumiSpacing.sm).padding(.vertical, ChogumiSpacing.xs)
            ChatSmileys(text: $model.notes.draft, isSmileyPickerOpen: smileys, isSending: !usable)
        }
    }
}

private struct RoomSubject: View {
    let id: Int
    let container: AppContainer
    let open: () -> Void
    @State private var entry: UserCollectionBo?

    private var subtitle: String {
        guard let entry, entry.subjectType == .anime || entry.subjectType == .real else { return "查看条目与进度" }
        let total = [entry.subject?.totalEpisodes, entry.subject?.eps].compactMap { $0 }.first { $0 > 0 }
        return "已看 \(entry.epStatus)" + (total.map { " / \($0)" } ?? "") + " 话"
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: ChogumiSpacing.sm) {
                if let cover = entry?.subject?.coverURL {
                    SubjectPoster(rawURL: cover, quality: container.preferences?.coverQuality ?? .default, cornerRadius: ChogumiRadius.sm)
                        .frame(width: ChogumiSpacing.xxl, height: ChogumiSpacing.xxl * 1.5)
                }
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: entry?.subject?.displayName ?? "Bangumi 条目 #\(id)")
                        .font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.inkPrimary).lineLimit(2)
                    Text(verbatim: subtitle).font(ChogumiTypography.badge).foregroundStyle(ChogumiColors.accent)
                }
                Image(systemName: "chevron.right").font(ChogumiTypography.badge)
            }
            .padding(ChogumiSpacing.sm)
            .background(.thinMaterial, in: ChogumiCornerShape(radius: ChogumiRadius.md))
        }
        .buttonStyle(.plain)
        .task(id: id) {
            guard let session = container.accountSession else { return }
            let value = try? await container.collectionStore.cachedCollection(subjectId: id, expectedSession: session)
            if !Task.isCancelled && session == container.accountSession { entry = value }
        }
    }
}

private struct RoomSwipe: ViewModifier {
    let enabled: Bool
    let reply: () -> Void
    @GestureState private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content.offset(x: offset)
            .simultaneousGesture(DragGesture(minimumDistance: ChogumiSpacing.md)
                .updating($offset) { value, shift, _ in
                    if enabled && value.translation.width > abs(value.translation.height) {
                        shift = min(value.translation.width, ChogumiSpacing.xxl * 2)
                    }
                }
                .onEnded { value in
                    if enabled && value.translation.width > ChogumiSpacing.xxl && value.translation.width > abs(value.translation.height) {
                        reply()
                    }
                })
            .accessibilityAction(named: Text("回复"), reply)
    }
}

private struct RoomAvatar: View {
    let message: DollarsMessage
    let open: () -> Void
    let insertMention: () -> Void
    @State private var held: UInt64 = 0

    var body: some View {
        let profile = MonoCircularAvatarView(rawURL: message.avatar, name: message.name, seed: message.uid,
                                             size: InboxLayoutMetrics.pmBubbleAvatarSize, quality: .auto)
        if message.userKey.isEmpty {
            profile.accessibilityHidden(true)
        } else {
            Button {
                if !ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(lastLongPressNanos: held, nowNanos: CommitClock.nowNanos()) {
                    open()
                }
            } label: { profile.contentShape(Circle()) }
            .buttonStyle(.plain)
            .chogumiScrollSafeLongPress(
                onBegan: { _ in held = CommitClock.nowNanos(); insertMention() },
                onEnded: { held = CommitClock.nowNanos() }
            )
            .accessibilityLabel(Text(verbatim: "查看 \(message.name) 的主页"))
            .accessibilityAction(named: Text(verbatim: "提及 \(message.name)")) { insertMention() }
        }
    }
}
