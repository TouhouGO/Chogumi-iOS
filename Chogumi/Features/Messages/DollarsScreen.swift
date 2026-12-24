import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import PhotosUI
import SwiftUI

enum RoomPanel: String, Identifiable {
    case privacy, settings, search, authorize, attach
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
    @State private var retry = 0
    @State private var smileys = false
    @State private var reader = RoomReader()
    @State private var viewportHeight: CGFloat = 0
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
            .navigationTitle("Re:Dollars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ChogumiColors.canvas, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Re:Dollars").font(ChogumiTypography.navigationTitle)
                        Text("所有人可见")
                            .font(.caption2)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .accessibilityLabel("公共聊天室，所有人可见")
                    }
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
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
            .overlay {
                if let selected, let message = model.rows.first(where: { $0.id == selected }) {
                    GeometryReader { geometry in
                        RoomActions(message: message, model: model, dismiss: { self.selected = nil },
                                    authorize: { panel = .authorize }, reply: reply, mention: mention) {
                            bubble(message, starts: true, ends: true, width: geometry.size.width)
                        }
                    }
                }
            }
            .animation(motion, value: selected)
            .sheet(item: $panel) { presented in
                RoomSheet(
                    page: presented, model: model, jump: jump,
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
            .onChange(of: media.error) { _, message in
                if let message { container.failureNotices.post(failure: .badResponse, message: message); media.error = nil }
            }
            .onChange(of: scenePhase) { _, phase in if phase != .active { media.stop() } }
            .onDisappear {
                if reader.restored { rememberReading() }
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
        @Bindable var reader = reader
        let atBottom = reader.atBottom
        let lines = DollarsLine.group(rows, firstUnread: reader.marker, zone: BangumiSite.displayTimeZone)
        return GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if model.connected && !history.oldestReached && rows.count < 2_000 {
                        Button("加载更早的消息") { model.refreshNow(older: true) }.disabled(model.busy)
                    }
                    ForEach(lines) { line in
                        VStack(spacing: ChogumiSpacing.xs) {
                            if line.newDay { dayLabel(line.message.timestamp) }
                            if reader.marker == line.id {
                                Text("以下是新消息").font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.accent)
                            }
                            row(line, width: geometry.size.width)
                        }
                        .padding(.top, line.starts ? ChogumiSpacing.sm : ChogumiSpacing.xxs)
                        .background(reader.flash == line.id ? ChogumiColors.accent.opacity(0.16) : .clear)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("roomViewport")) } action: { rect in
                            reader.measured(line.id, rect)
                        }
                        .onDisappear { reader.forget(line.id) }
                        .id(line.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, ChogumiSpacing.xxs)
            }
            .coordinateSpace(name: "roomViewport")
            .scrollPosition($reader.position)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .alignment)
            .defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .scrollDismissesKeyboard(.interactively)
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.1) { ids in
                if !ids.isEmpty { reader.visible = ids }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { reader.tracking = true }
                if reader.restored && phase == .idle {
                    if reader.atBottom { reader.tracking = false }
                    rememberReading()
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
                // 首次布局由 initialOffset 处理，避免和长列表的末行估高抢同一轮滚动。
                if reader.height > 0 { viewportHeight = height }
                reader.height = height
            }
            .task(id: viewportHeight) {
                // 输入栏伸缩期间惰性列表会重新估高。等这一轮布局完成，按末条身份贴底。
                guard viewportHeight > 0, reader.atBottom, reader.trail.depth == 0 else { return }
                await Task.yield()
                guard !Task.isCancelled, reader.atBottom, !reader.tracking, let last = reader.last else { return }
                reader.position.scrollTo(id: last, anchor: .bottom)
            }
            .onScrollGeometryChange(for: RoomViewport.self) { scroll in
                RoomViewport(top: scroll.contentOffset.y + scroll.contentInsets.top,
                             remaining: scroll.contentSize.height - scroll.contentOffset.y - scroll.contentInsets.top - scroll.containerSize.height)
            } action: { _, viewport in
                reader.moved(to: viewport.top)
                guard reader.tracking else { return }
                let near = viewport.remaining < ChogumiSpacing.sm
                if reader.atBottom != near {
                    reader.atBottom = near
                    if near && reader.restored {
                        model.notes.read = rows.last?.id
                        model.notes.anchor = nil
                    }
                }
                let show = viewport.remaining > (reader.showLatest ? ChogumiSpacing.sm : ChogumiControlMetrics.circularIconSide * 2)
                if show != reader.showLatest { reader.showLatest = show }
            }
            .onAppear {
                guard !reader.restored else { return }
                reader.restored = true
                reader.last = rows.last?.id
                if let index = rows.firstIndex(where: { $0.id == model.notes.read }), index < rows.count - 1 {
                    reader.marker = rows[index + 1].id
                }
                if let position = DollarsHistory.resume(in: rows, anchor: model.notes.anchor, read: model.notes.read) {
                    reader.atBottom = false
                    reader.showLatest = true
                    reader.position.scrollTo(id: position, anchor: .bottom)
                } else {
                    model.notes.read = rows.last?.id
                }
            }
            .onChange(of: rows.last?.id) { _, last in
                reader.last = last
                if reader.atBottom, let last {
                    reader.position.scrollTo(id: last, anchor: .bottom)
                    model.notes.read = last
                }
            }
            .id(reader.bottomGeneration)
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
        let anchor = reader.atBottom ? nil : reader.visible.last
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
        reader.follow(message, from: source, last: model.rows.last?.id)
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
                .chogumiScrollSafeLongPress(onBegan: { _ in showActions(message) }, onEnded: {})
                .accessibilityAction(named: Text("消息操作")) { showActions(message) }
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
            source: message.chatText, contentKey: nil, mine: message.mine, startsRun: starts, endsRun: ends,
            maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: width, mine: message.mine),
            readingTextSize: container.preferences?.readingTextSize ?? .standard, navigation: navigation, grouped: true
        ) { body in
            RoomBubble(message: message, starts: starts, parent: model.parent(ref), text: body,
                       saved: model.notes.saved.contains(message.id), addressed: model.addressed(message),
                       follow: { follow($0, from: message.id) }) {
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
                    RoomReactions(message: message, viewer: model.viewer) { emoji in
                        if let id = message.roomID, model.authorized && model.connected {
                            loginGate.run { model.react(id, emoji: emoji) }
                        } else { showActions(message) }
                    }
                }
            }
        }
    }

    private var composer: some View {
        @Bindable var model = model
        let usable = !model.isSending && !media.recording
        let ready = usable && model.notes.pending == nil && (!model.notes.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || media.bytes != nil)
        let canAttach = (media.bytes == nil || model.connected) && (model.notes.reply == nil || (model.connected && model.parent(model.notes.reply) != nil))
        return VStack(spacing: 0) {
            GlassEffectContainer(spacing: ChogumiSpacing.xs) {
                VStack(spacing: ChogumiSpacing.xs) {
                    RoomStatus(model: model, media: media, reader: reader, jump: jump, mention: mention)
                    HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                        Button { panel = .attach } label: {
                            Image(systemName: "plus").font(ChogumiTypography.sectionTitle)
                                .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("添加到消息")
                        .glassEffect(.regular.interactive(), in: .circle)
                        .disabled(media.recording)
                        VStack(spacing: 0) {
                            if let id = model.notes.reply {
                                HStack(spacing: 0) {
                                    RoomReplyTile(parent: model.parent(id), composing: true, follow: jump)
                                    Button {
                                        model.notes.reply = nil
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                            .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                                    }.buttonStyle(.plain).accessibilityLabel("取消回复")
                                }
                                .padding(.leading, ChogumiSpacing.md).padding(.top, ChogumiSpacing.xs)
                            }
                            ChatComposerRow(
                                text: $model.notes.draft, isSmileyPickerOpen: $smileys, focus: $focused,
                                prompt: "公开发言…", sendLabel: "发送公开消息", isSending: !usable,
                                canSend: ready && canAttach, send: send,
                                voice: { panel = .attach }, hasAttachment: media.bytes != nil
                            ) { EmptyView() }
                        }
                        .glassEffect(.regular, in: ChogumiCornerShape(radius: ChogumiControlMetrics.circularIconSide / 2))
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm).padding(.vertical, ChogumiSpacing.xs)
            ChatSmileys(text: $model.notes.draft, isSmileyPickerOpen: smileys, isSending: !usable)
        }
        .background(ChogumiColors.canvas.ignoresSafeArea(edges: .bottom))
    }

    private func send() {
        let id = media.attachmentID
        loginGate.run {
            model.send(file: media.bytes, audio: media.audio) {
                media.consume(id)
                if !reader.atBottom || reader.trail.depth > 0 { reader.latest() }
            }
        }
    }
}

private struct RoomViewport: Equatable {
    let top: CGFloat
    let remaining: CGFloat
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
