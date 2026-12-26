import ChogumiModel
import ChogumiUI
import SwiftUI

struct RoomSheet: View {
    let page: RoomPanel
    @Bindable var model: DollarsViewModel
    let jump: (DollarsMessage) -> Void
    let pick: () -> Void
    let record: () -> Void
    @State private var token = ""
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        switch page {
        case .privacy: "连接 Re:Dollars"
        case .settings: "聊天室设置"
        case .search: "查找消息"
        case .authorize: "组件独立授权"
        case .attach: "添加到消息"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .settings: settings
                case .privacy: List { privacy }
                case .attach: attachments
                case .search: search(.all)
                case .authorize: List { authorization }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents(page == .settings ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .onDisappear {
            if page == .privacy && model.notes.enhanced == nil { model.selectService(false) }
        }
    }

    private var privacy: some View {
        Section {
            Text("公共发言会提交给 Bangumi，也可能被第三方收录。连接 rd.ry.mk 可同步历史、引用和回应。图片和语音由 up.ry.mk 公开托管。不会转交 Bangumi 登录凭据。")
            Button("连接 Re:Dollars") { model.selectService(true); dismiss() }
            Button("仅使用 Bangumi 原站") { model.selectService(false); dismiss() }
        }
    }

    @ViewBuilder private var authorization: some View {
        if model.authorized {
            Button("解除组件授权", role: .destructive) { model.logout() }
        } else {
            Section {
                SecureField("Re:Dollars 专用令牌", text: $token)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                Button("验证身份") { model.authorize(token.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                    .disabled(model.busy || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } footer: {
                Text("授权后可回应消息。必须匹配当前账号，令牌仅在本次聊天室保留。请勿输入 Bangumi 令牌或 Cookie。")
            }
        }
    }

    private var settings: some View {
        List {
            Section {
                NavigationLink(model.connected ? "已连接 Re:Dollars" : "使用 Bangumi 原站") {
                    List { privacy }.navigationTitle("服务与隐私")
                }
                if model.connected {
                    NavigationLink("回应授权") { List { authorization }.navigationTitle("组件独立授权") }
                }
                Picker("聊天室内提醒", selection: $model.notes.alerts) {
                    Text("全部消息").tag(0)
                    Text("回复与提及").tag(1)
                    Text("静音").tag(2)
                }
            }
            Section {
                NavigationLink("我的收藏") { search(.saved).navigationTitle("我的收藏") }
                NavigationLink("图片与语音") { search(.media).navigationTitle("图片与语音") }
            }
            .disabled(model.history.valueOrNil == nil)
            Section("已屏蔽用户") {
                if model.notes.blocked.isEmpty { Text("没有屏蔽的用户").foregroundStyle(.secondary) }
                ForEach(model.notes.blocked.sorted(), id: \.self) { uid in
                    let user = model.history.valueOrNil?.messages.last { $0.uid == uid && !$0.removed }
                    let target = user.map { "\($0.name) #\(uid)" } ?? "#\(uid)"
                    Button("解除屏蔽 \(target)") { model.notes.blocked.remove(uid) }
                }
            }
        }
    }

    private var attachments: some View {
        List {
            Section {
                Button("选择图片", systemImage: "photo") { dismiss(); pick() }.disabled(!model.connected)
                Button("录制语音") { dismiss(); record() }.disabled(!model.connected)
                Button(model.notes.masked ? "取消剧透标记" : "标记文字剧透", systemImage: "eye.slash") {
                    model.notes.masked.toggle()
                    dismiss()
                }
            } footer: {
                Text("附件需连接组件。点发送才会公开上传至 up.ry.mk。剧透标记仅遮住文字。")
            }
        }
    }

    private func search(_ scope: RoomSearch.Scope) -> some View {
        RoomSearch(model: model, scope: scope) { message in
            dismiss()
            jump(message)
        }
    }
}

private struct RoomSearch: View {
    enum Scope { case all, mentions, saved, media }
    let model: DollarsViewModel
    @State var scope: Scope
    let jump: (DollarsMessage) -> Void
    @State private var query = ""

    private var matches: [DollarsMessage] {
        model.rows.reversed().filter { row in
            switch scope {
            case .mentions where !model.addressed(row): return false
            case .saved where !model.notes.saved.contains(row.id): return false
            case .media where !row.media || row.masked: return false
            default: break
            }
            return query.isEmpty || row.name.localizedCaseInsensitiveContains(query) ||
                row.preview.localizedCaseInsensitiveContains(query) || (!row.masked && row.content.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        List {
            let found = matches
            if found.isEmpty {
                ContentUnavailableView {
                    Label("没有匹配的消息", systemImage: "magnifyingglass")
                } description: {
                    Text("仅查找已加载的消息。")
                }
                .listRowBackground(Color.clear)
            }
            ForEach(found) { row in
                Button {
                    jump(row)
                } label: {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: row.name).font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.accent)
                        Text(verbatim: row.preview).lineLimit(2)
                    }
                }.buttonStyle(.plain)
            }
            if model.connected, let history = model.history.valueOrNil, !history.oldestReached, history.messages.count < DollarsHistory.maximumLoaded {
                Button("加载更早的消息") { model.refreshNow(older: true) }.disabled(model.busy)
            }
        }
        .listStyle(.plain)
        .safeAreaBar(edge: .top, spacing: 0) {
            Picker("筛选", selection: $scope) {
                Text("全部").tag(Scope.all)
                Text("提及我").tag(Scope.mentions)
                Text("收藏").tag(Scope.saved)
                Text("媒体").tag(Scope.media)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.xs)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索记录或发言人")
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

struct RoomStatus: View {
    let model: DollarsViewModel
    let media: RoomMedia
    let mention: (DollarsMessage) -> Void

    var body: some View {
        VStack(spacing: ChogumiSpacing.xxs) {
            if model.history.valueOrNil != nil && model.notes.enhanced == true && !model.connected {
                HStack {
                    Text("组件暂时离线，使用原站收发")
                    Button("重连") { model.refreshNow() }
                }
            }
            if model.notes.masked {
                HStack {
                    Text("已标记剧透，其他客户端可能显示原文")
                    Button("取消") { model.notes.masked = false }
                }
            }
            if media.bytes != nil || media.recording {
                HStack {
                    if let image = media.photo {
                        Image(uiImage: image).resizable().scaledToFit().frame(height: ChogumiSpacing.xxl * 2)
                    }
                    if media.recording { Button("停止录音 \(media.seconds)s") { media.stop() } }
                    else if media.audio { Button("试听语音 \(media.seconds)s") { media.preview() } }
                    Spacer()
                    Button("取消附件") { media.clear() }
                }
            }
            if let typed = model.notes.draft.firstMatch(of: /(?:^|\s)@([^@\s]{0,24})$/) {
                let part = String(typed.1)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(candidates(part)) { user in
                            Button("@\(user.name) #\(user.uid)") { mention(user) }
                        }
                    }
                }
            }
        }
        .font(ChogumiTypography.meta)
    }

    private func candidates(_ part: String) -> [DollarsMessage] {
        var ids: Set<Int> = []
        return Array(model.rows.reversed().filter {
            !$0.mine && $0.uid > 0 && (part.isEmpty || $0.name.localizedCaseInsensitiveContains(part)) && ids.insert($0.uid).inserted
        }.prefix(10))
    }
}

/// 浮在消息上方。触点间隙保留给滚动，按钮出现和消失不改变输入栏或消息视口。
struct RoomNavigation: View {
    let model: DollarsViewModel
    let reader: RoomReader
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var motion: Animation? { ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion) }
    private var side: CGFloat { ChogumiControlMetrics.circularIconSide }

    var body: some View {
        let rows = model.rows
        let last = model.lastID
        let back = reader.trail.depth > 0
        let latest = !reader.atBottom && !reader.trail.returnsToLatest(last)
        if last != nil && (back || latest) {
            let unread = DollarsUnread(rows: rows, read: model.notes.read, alerts: model.notes.alerts,
                                       visited: reader.visited, addressed: model.addressed)
            GlassEffectContainer(spacing: 0) {
                HStack(spacing: ChogumiSpacing.sm) {
                    if !reader.atBottom, let next = unread.mentions.first {
                        let count = unread.mentions.count
                        action("at", count: count, label: "下一条提及，还有 \(count) 条") {
                            withAnimation(motion) { reader.follow(next, last: last, mention: true) }
                        }
                    }
                    Spacer(minLength: 0)
                    if back { returnButton(rows, last: last) }
                    if latest {
                        action("arrow.down", count: unread.count,
                               label: unread.count > 0 ? "回到最新，\(unread.count) 条新消息" : "回到最新") {
                            reader.latest()
                        }
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.bottom, ChogumiSpacing.sm)
            .sensoryFeedback(.selection, trigger: reader.visited.count) { old, new in new > old }
        }
    }

    private func action(_ icon: String, count: Int, label: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: icon).font(ChogumiTypography.bodyReading.weight(.semibold))
                if count > 0 {
                    Text(verbatim: count > 99 ? "99+" : String(count))
                        .font(ChogumiTypography.numericBadge)
                        .contentTransition(.numericText(value: Double(count)))
                }
            }
            .lineLimit(1)
            .padding(.horizontal, count > 0 ? ChogumiSpacing.sm : 0)
            .frame(minWidth: side, minHeight: side)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .fixedSize()
        .layoutPriority(1)
        .foregroundStyle(count == 0 ? ChogumiColors.inkPrimary : ChogumiColors.accent)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel(Text(verbatim: label))
    }

    private func returnButton(_ rows: [DollarsMessage], last: String?) -> some View {
        let depth = reader.trail.depth
        let source = rows.first { $0.id == reader.trail.source }?.preview ?? ""
        return Button {
            withAnimation(motion) { reader.back(rows, last: last) }
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                ViewThatFits(in: .horizontal) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        Label("回到刚才", systemImage: "arrow.uturn.backward")
                            .labelStyle(.titleAndIcon)
                            .fixedSize()
                    }
                    Image(systemName: "arrow.uturn.backward")
                }
                if depth > 1 {
                    Text(depth, format: .number).font(ChogumiTypography.numericBadge)
                        .contentTransition(.numericText(value: Double(depth)))
                        .foregroundStyle(ChogumiColors.onAccent)
                        .padding(ChogumiSpacing.xxs).background(ChogumiColors.accent, in: .circle)
                }
                if !source.isEmpty && !dynamicTypeSize.isAccessibilitySize {
                    Text(verbatim: source).font(ChogumiTypography.meta)
                        .foregroundStyle(.secondary).layoutPriority(-1)
                }
            }
            .font(ChogumiTypography.body.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .lineLimit(1)
            .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? ChogumiSpacing.xs : ChogumiSpacing.md)
            .frame(minWidth: side, minHeight: side)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel(Text(verbatim: depth > 1 ? "回到刚才，剩余 \(depth) 层" : "回到刚才"))
        .accessibilityValue(Text(verbatim: source))
    }
}
