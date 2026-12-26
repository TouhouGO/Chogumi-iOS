import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import PhotosUI
import SwiftUI

enum RoomPanel: String, Identifiable {
    case privacy, settings, search, authorize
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
    @State private var selected: String?
    @State private var masks = BBCodeMaskRevealStore(maxEntries: DollarsHistory.maximumLoaded)
    @State private var blocking: DollarsMessage?
    @State private var editing: DollarsMessage?
    @State private var withdrawing: DollarsMessage?
    @State private var reactionTarget: RoomReactionTarget?
    @Namespace private var reactionNamespace
    @State private var retry = 0
    @State private var smileys = false
    @State private var reader = RoomReader()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            .navigationTitle("Dollars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ChogumiColors.canvas, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                if #available(iOS 27, *) {
                    ToolbarItem(placement: .topBarTrailing) { searchButton }
                        .visibilityPriority(.high)
                    ToolbarItem(placement: .topBarPinnedTrailing) { settingsButton }
                } else {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        searchButton
                        settingsButton
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if case .authenticated = container.sessionState {
                    switch model.history {
                    case .pending: composer.disabled(true).accessibilityHidden(true)
                    case .ready: composer
                    case .failed: EmptyView()
                    }
                }
            }
            .overlay {
                if let selected, let message = model.rows.first(where: { $0.id == selected }) {
                    GeometryReader { geometry in
                        RoomActions(message: message, model: model, dismiss: { self.selected = nil },
                                    authorize: { panel = .authorize }, reply: reply, mention: mention,
                                    confirmBlock: { blocking = message },
                                    edit: { editing = message }, withdraw: { withdrawing = message }) {
                            bubble(message, starts: true, ends: true, width: geometry.size.width)
                        }
                    }
                }
            }
            .environment(\.chogumiBBCodeMaskStore, masks)
            .animation(motion, value: selected)
            .confirmationDialog("在聊天室屏蔽此用户？", isPresented: Binding(
                get: { blocking != nil }, set: { if !$0 { blocking = nil } }
            ), titleVisibility: .visible, presenting: blocking) { message in
                Button("屏蔽", role: .destructive) { model.block(message) }
                Button("取消", role: .cancel) {}
            } message: { message in
                Text("将隐藏\(message.name)在此聊天室的消息，保留输入框里的草稿。可在聊天室设置中解除屏蔽。")
            }
            .sheet(item: $reactionTarget) { target in
                RoomReactionUsers(target: target, model: model, container: container, namespace: reactionNamespace,
                                  onOpenUser: navigation.onOpenUser)
            }
            .sheet(item: $panel) { presented in
                RoomSheet(page: presented, model: model, jump: jump)
            }
            .sheet(item: $editing) { message in
                RoomRevision(message: message, model: model)
            }
            .photosPicker(isPresented: $showPicker, selection: $picked, matching: .images)
            .task(id: picked) {
                guard let picked else { return }
                await media.load(picked)
                if !Task.isCancelled { self.picked = nil }
            }
            .task(id: recordingRequest) {
                if recordingRequest { await media.record(); recordingRequest = false }
            }
            .onChange(of: media.error) { _, message in
                if let message { container.failureNotices.post(failure: .badResponse, message: message); media.error = nil }
            }
            .onChange(of: model.rows) { previous, rows in
                if let selected, !rows.contains(where: { $0.id == selected }) { self.selected = nil }
                if let withdrawing, model.parent(withdrawing.roomID)?.id != withdrawing.id { self.withdrawing = nil }
                reader.applyRevisions(from: previous, to: rows)
            }
            .onChange(of: scenePhase) { _, phase in if phase != .active { media.stop() } }
            .onDisappear {
                if reader.restored { rememberReading() }
                media.clear()
            }
    }

    private var searchButton: some View {
        Button("查找消息", systemImage: "magnifyingglass") { panel = .search }
            .disabled(model.history.valueOrNil == nil)
    }

    private var settingsButton: some View {
        Button("聊天室设置", systemImage: "ellipsis") { panel = .settings }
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
                PageStateCopy(title: "Dollars", message: "登录后即可加入公共聊天室。", primaryActionTitle: SignInPrompt.defaultActionTitle)
            ), onPrimaryAction: { container.requestLogin() })
        case .authenticated:
            room
                .task(id: scenePhase == .active ? model.presenceMode : nil) {
                    if scenePhase == .active { await model.watchPresence() }
                }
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
        case .pending:
            RoomSkeleton(navigation: navigation, readingTextSize: container.preferences?.readingTextSize ?? .standard)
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
            if rows.isEmpty && model.notes.outbox.isEmpty {
                PageStatusView(state: PageState<Never>.empty(PageStateCopy(title: "还没有发言", message: "在下方输入第一条公开消息。")))
            } else {
                stream(rows, history: history)
            }
        }
    }

    private func stream(_ rows: [DollarsMessage], history: DollarsHistory) -> some View {
        let atBottom = reader.atBottom
        let generation = reader.bottomGeneration
        return GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if model.connected && !history.oldestReached && history.messages.count < DollarsHistory.maximumLoaded {
                        Button("加载更早的消息") { model.refreshNow(older: true) }.disabled(model.busy)
                    }
                    ForEach(model.lines) { line in
                        VStack(spacing: ChogumiSpacing.xs) {
                            if line.newDay { dayLabel(line.message.timestamp) }
                            if model.firstUnread == line.id {
                                Text("以下是新消息").font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.accent)
                            }
                            row(line, width: geometry.size.width)
                        }
                        .padding(.top, line.starts ? ChogumiSpacing.sm : ChogumiSpacing.xxs)
                        .background(reader.flash == line.id ? ChogumiColors.accent.opacity(0.16) : .clear)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("roomViewport")) } action: { rect in
                            if generation == reader.bottomGeneration { reader.measured(line.id, rect) }
                        }
                        .onDisappear {
                            // 回到最新时同一行可能先在新列表量完，再从旧列表消失。
                            if generation == reader.bottomGeneration { reader.forget(line.id) }
                        }
                        .id(line.id)
                    }
                    ForEach(model.notes.outbox) { post in
                        RoomPostBubble(post: post, width: geometry.size.width, model: model, navigation: navigation, jump: jump)
                            .id(post.id.uuidString)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, ChogumiSpacing.xxs)
            }
            .coordinateSpace(name: "roomViewport")
            .modifier(RoomScrollPosition(reader: reader))
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .alignment)
            .defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .scrollDismissesKeyboard(.interactively)
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.1) { ids in
                if generation == reader.bottomGeneration { reader.visible = ids }
            }
            .onScrollPhaseChange { _, phase in
                guard generation == reader.bottomGeneration else { return }
                reader.animating = phase == .animating
                if phase == .interacting { reader.tracking = true }
                if reader.restored && phase == .idle {
                    reader.tracking = false
                    rememberReading()
                }
            }
            .onScrollGeometryChange(for: DollarsViewport.self) { scroll in
                DollarsViewport(top: scroll.contentOffset.y + scroll.contentInsets.top,
                                height: scroll.containerSize.height, contentHeight: scroll.contentSize.height)
            } action: { _, viewport in
                guard generation == reader.bottomGeneration else { return }
                reader.moved(to: viewport)
                guard reader.tracking else { return }
                let near = viewport.nearBottom
                if reader.atBottom != near {
                    reader.atBottom = near
                    if near && reader.restored {
                        model.notes.read = rows.last?.id
                        model.notes.anchor = nil
                    }
                }
            }
            .onAppear {
                guard !reader.restored else { return }
                reader.restored = true
                if let position = DollarsHistory.resume(in: rows, anchor: model.notes.anchor, read: model.notes.read) {
                    reader.atBottom = false
                    reader.requestedPosition.scrollTo(id: position, anchor: .bottom)
                } else {
                    model.notes.read = rows.last?.id
                }
            }
            .onChange(of: model.lastID) { _, last in
                if reader.atBottom, let last {
                    reader.requestedPosition.scrollTo(id: last, anchor: .bottom)
                    model.notes.read = rows.last?.id
                }
            }
            .onChange(of: rows.last?.id) { _, last in
                if reader.atBottom { model.notes.read = last }
            }
            .overlay(alignment: .bottom) {
                RoomNavigation(model: model, reader: reader)
            }
            .id(generation)
            .onChange(of: reader.bottomGeneration) {
                model.notes.read = rows.last?.id
                model.notes.anchor = nil
            }
            .task(id: reader.flash) {
                guard reader.flash != nil else { return }
                do {
                    try await Task.sleep(for: .milliseconds(1_250))
                    withAnimation(motion) { reader.flash = nil }
                } catch { return }
            }
        }
    }

    private var motion: Animation? { ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion) }

    private func rememberReading() {
        let rows = model.rows
        let anchor = reader.atBottom ? nil : reader.visible.last { id in rows.contains { $0.id == id } }
        if model.notes.anchor != anchor { model.notes.anchor = anchor }
    }

    private func dayLabel(_ seconds: Int64) -> some View {
        let date = Date(timeIntervalSince1970: TimeInterval(seconds))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let today = Date(timeIntervalSince1970: TimeInterval((appTime ?? container.appTime).nowMillis) / 1_000)
        let label = calendar.isDate(date, inSameDayAs: today) ? "今天" : ChogumiTextFormatting.formatPastDate(
            millis: seconds * 1_000, nowMillis: (appTime ?? container.appTime).nowMillis, timeZone: calendar.timeZone
        )
        return Text(verbatim: label)
            .font(ChogumiTypography.badge)
            .foregroundStyle(ChogumiColors.inkSecondary)
            .padding(.horizontal, ChogumiSpacing.sm).padding(.vertical, ChogumiSpacing.xxs)
            .background(.regularMaterial, in: .capsule)
    }

    private func jump(_ message: DollarsMessage) {
        follow(message, from: nil)
    }

    private func follow(_ message: DollarsMessage, from source: String?) {
        guard model.rows.contains(where: { $0.id == message.id }) else { return }
        withAnimation(motion) { reader.follow(message, from: source, last: model.lastID) }
    }

    private func reply(_ message: DollarsMessage) {
        guard let id = message.roomID, model.connected else { return }
        model.notes.reply = id
        smileys = false
        focused = true
    }

    private func mention(_ message: DollarsMessage) {
        guard message.uid > 0 else { return }
        smileys = false
        let text = model.notes.draft
        let prefix = text.replacingOccurrences(of: #"(?:^|(?<=\s))@[^@\s]*$"#, with: "", options: .regularExpression)
        model.notes.mentions[message.name] = message.uid
        model.notes.draft = message.appendingMention(to: prefix)
        focused = true
    }

    private func row(_ line: DollarsLine, width: CGFloat) -> some View {
        let message = line.message
        return HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
            if !message.mine {
                if line.ends {
                    RoomAvatar(
                        message: message, open: { navigation.onOpenUser(message.userKey) },
                        insertMention: { mention(message) }
                    )
                } else {
                    Color.clear.frame(width: InboxLayoutMetrics.pmBubbleAvatarSize, height: 0)
                }
            }
            bubble(message, starts: line.starts, ends: line.ends, width: width)
                .modifier(RoomSwipe(enabled: model.connected && message.roomID != nil, reply: { reply(message) }))
                .chogumiScrollSafeLongPress(
                    shouldIgnoreTouchView: { $0 is ChogumiLongPressInterceptingTouchView },
                    onBegan: { _ in showActions(message) }, onEnded: {}
                )
                .accessibilityAction(named: Text("消息操作")) { showActions(message) }
                .confirmationDialog("从 Re:Dollars 撤回这条消息？", isPresented: Binding(
                    get: { withdrawing?.id == message.id },
                    set: { if !$0, withdrawing?.id == message.id { withdrawing = nil } }
                ), titleVisibility: .visible, presenting: withdrawing) { target in
                    Button("撤回消息", role: .destructive) {
                        loginGate.run {
                            model.revise(target, replacement: nil) { failure in
                                if let failure { model.reportComponent(failure) }
                            }
                        }
                    }
                    .disabled(!model.canManage(target) || !model.authorized || model.busy)
                    Button("取消", role: .cancel) {}
                } message: { _ in
                    Text("只会移除 Re:Dollars 中的消息。Bangumi 原站发言和已上传的文件仍会保留。")
                }
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
    }

    private func showActions(_ message: DollarsMessage) {
        focused = false
        smileys = false
        selected = message.id
    }

    private func bubble(_ message: DollarsMessage, starts: Bool, ends: Bool, width: CGFloat) -> some View {
        let ref = message.replyTo
        return ChatBubble(
            source: message.chatText, contentKey: message.id, mine: message.mine, startsRun: starts, endsRun: ends,
            maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: width, mine: message.mine),
            readingTextSize: container.preferences?.readingTextSize ?? .standard, navigation: navigation, grouped: true
        ) { body in
            RoomBubble(message: message, starts: starts, parent: model.parent(ref), text: body,
                       saved: model.notes.saved.contains(message.id), addressed: model.addressed(message),
                       online: model.online?.contains(message.uid) == true,
                       follow: { follow($0, from: message.id) }, showActions: { showActions(message) },
                       revealed: revealBinding(message.id)) {
                if let id = message.subject {
                    RoomSubject(id: id, container: container, mine: message.mine) { navigation.onOpenRoute(.subject(id: id)) }
                }
                if let url = message.audioURL {
                    if media.unavailable == url {
                        Button("打开语音链接") { navigation.openExternal(url, fallback: openURL) }
                    } else {
                        let active = media.playing == url
                        Button(active ? (media.loading ? "取消加载" : "停止播放") : "播放语音",
                               systemImage: active ? "stop.fill" : "play.fill") {
                            media.toggle(url) { await model.voice(url) }
                        }.buttonStyle(.plain).disabled(media.recording)
                    }
                }
                if !message.reactions.isEmpty {
                    RoomReactions(message: message, viewer: model.viewer, namespace: reactionNamespace) { emoji in
                        if let id = message.roomID, model.connected {
                            if model.authorized { loginGate.run { model.react(id, emoji: emoji) } }
                            else { panel = .authorize }
                        } else { reactionTarget = RoomReactionTarget(id: message.id, code: emoji) }
                    } show: { target in
                        reactionTarget = target
                    }
                }
            }
        }
    }

    private func revealBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { masks.isRevealed(contentKey: id, maskIndex: 0) },
            set: { masks.setRevealed($0, contentKey: id, maskIndex: 0) }
        )
    }

    private func attachmentMenu(action: DollarsComposerAction) -> some View {
        Menu {
            Section {
                Button("选择图片", systemImage: "photo") { showPicker = true }
                if action == .send {
                    Button("录制语音", systemImage: "mic") { recordingRequest = true }
                }
            } header: {
                if !model.connected { Text("附件需连接 Re:Dollars") }
            }
            .disabled(!model.connected)
            Button(model.notes.masked ? "取消剧透标记" : "标记文字剧透", systemImage: "eye.slash") {
                model.notes.masked.toggle()
            }
        } label: {
            Image(systemName: "plus").font(ChogumiTypography.sectionTitle)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                .contentShape(Circle())
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("添加到消息")
        .glassEffect(.regular.interactive(), in: .circle)
    }

    private var composer: some View {
        @Bindable var model = model
        let action = DollarsComposerAction(text: model.notes.draft, hasAttachment: media.bytes != nil, uploading: model.isSending)
        let preparing = media.recording || recordingRequest || picked != nil
        let ready = action == .send && !preparing && model.history.valueOrNil != nil
        let canAttach = (media.bytes == nil || model.connected) &&
            (model.notes.reply == nil || (model.connected && model.parent(model.notes.reply) != nil))
        return VStack(spacing: 0) {
            GlassEffectContainer(spacing: ChogumiSpacing.xs) {
                VStack(spacing: ChogumiSpacing.xs) {
                    RoomStatus(model: model, media: media, mention: mention)
                    HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                        attachmentMenu(action: action).disabled(preparing)
                        VStack(spacing: 0) {
                            if let id = model.notes.reply {
                                HStack(spacing: 0) {
                                    RoomReplyTile(parent: model.parent(id), composing: true, follow: jump)
                                    Button {
                                        model.notes.reply = nil
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                            .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                                    }.buttonStyle(.plain).accessibilityLabel("取消回复")
                                }
                                .padding(.leading, ChogumiSpacing.md).padding(.top, ChogumiSpacing.xs)
                            }
                            ChatComposerRow(
                                text: $model.notes.draft, isSmileyPickerOpen: $smileys, focus: $focused,
                                prompt: "公开发言…", sendLabel: "发送公开消息", isSending: action == .uploading,
                                canSend: ready && canAttach, send: send,
                                voice: { recordingRequest = true }, showsMicrophone: action == .record,
                                canRecord: model.connected && !preparing
                            ) { EmptyView() }
                        }
                        .glassEffect(.regular, in: ChogumiCornerShape(radius: ChogumiControlMetrics.circularIconSide / 2))
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm).padding(.vertical, ChogumiSpacing.xs)
            ChatSmileys(text: $model.notes.draft, isSmileyPickerOpen: smileys, isSending: media.recording)
        }
        .background(ChogumiColors.canvas.ignoresSafeArea(edges: .bottom))
    }

    private func send() {
        let id = media.attachmentID
        loginGate.run {
            model.send(file: media.bytes, audio: media.audio, attachmentID: id) {
                media.consume(id)
                if !reader.atBottom || reader.trail.depth > 0 { reader.latest() }
            }
        }
    }
}

private struct RoomScrollPosition: ViewModifier {
    let reader: RoomReader
    @State private var position = ScrollPosition(idType: String.self)

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: reader.scrollRevision) {
                position = reader.requestedPosition
            }
    }
}

private struct RoomSwipe: ViewModifier {
    let enabled: Bool
    let reply: () -> Void
    @GestureState private var offset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let distance = ChogumiSpacing.xxl + ChogumiSpacing.lg

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content
                .offset(x: reduceMotion ? 0 : offset)
                .background(alignment: .leading) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .foregroundStyle(.secondary)
                        .padding(ChogumiSpacing.xs)
                        .background(.thinMaterial, in: .circle)
                        .opacity(min(1, offset / distance))
                        .accessibilityHidden(true)
                }
                .simultaneousGesture(DragGesture(minimumDistance: ChogumiSpacing.lg)
                    .updating($offset) { value, shift, _ in
                        if value.translation.width > abs(value.translation.height) * 1.6 {
                            shift = min(value.translation.width, distance * 1.32)
                        }
                    }
                    .onEnded { value in
                        if value.translation.width >= distance && value.translation.width > abs(value.translation.height) * 1.6 {
                            reply()
                        }
                    })
                .sensoryFeedback(.selection, trigger: offset >= distance) { _, ready in ready }
                .accessibilityAction(named: Text("回复"), reply)
        } else { content }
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
