import ChogumiModel
import ChogumiUI
import SwiftUI

struct RoomSheet: View {
    let page: RoomPanel
    @Bindable var model: DollarsViewModel
    let selected: DollarsMessage?
    let jump: (DollarsMessage) -> Void
    let mention: (DollarsMessage) -> Void
    let reply: (DollarsMessage) -> Void
    let pick: () -> Void
    let record: () -> Void
    @State private var query = ""
    @State private var token = ""
    @State private var filter = 0
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        switch page {
        case .privacy: "连接 Re:Dollars"
        case .settings: "聊天室设置"
        case .search: "查找消息"
        case .authorize: "组件独立授权"
        case .actions: selected?.name ?? "消息操作"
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
                case .search: search
                case .authorize: List { authorization }
                case .actions: actions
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
        .presentationDetents(page == .search || page == .settings ? [.large] : [.medium, .large])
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
                    .disabled(model.busy || token.isEmpty)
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
                NavigationLink("我的收藏") { search.navigationTitle("我的收藏").onAppear { filter = 2 } }
                NavigationLink("图片与语音") { search.navigationTitle("图片与语音").onAppear { filter = 3 } }
            }
            Section("已屏蔽用户") {
                if model.notes.blocked.isEmpty { Text("没有屏蔽的用户").foregroundStyle(.secondary) }
                ForEach(model.notes.blocked.sorted(), id: \.self) { uid in
                    Button("解除屏蔽 #\(uid)") { model.notes.blocked.remove(uid) }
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

    private var matches: [DollarsMessage] {
        model.rows.reversed().filter { row in
            switch filter {
            case 1 where !model.addressed(row): return false
            case 2 where !model.notes.saved.contains(row.id): return false
            case 3 where !row.media || row.masked: return false
            default: break
            }
            return query.isEmpty || row.name.localizedCaseInsensitiveContains(query) ||
                row.preview.localizedCaseInsensitiveContains(query) || (!row.masked && row.content.localizedCaseInsensitiveContains(query))
        }
    }

    private var search: some View {
        List {
            Picker("筛选", selection: $filter) {
                Text("全部").tag(0)
                Text("提及我").tag(1)
                Text("收藏").tag(2)
                Text("媒体").tag(3)
            }.pickerStyle(.segmented)
            let found = matches
            if found.isEmpty { Text("已加载的消息中没有匹配结果").foregroundStyle(.secondary) }
            ForEach(found) { row in
                Button {
                    dismiss()
                    jump(row)
                } label: {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: row.name).font(ChogumiTypography.meta).foregroundStyle(ChogumiColors.accent)
                        Text(verbatim: row.preview).lineLimit(2)
                    }
                }.buttonStyle(.plain)
            }
            if model.connected, let history = model.history.valueOrNil, !history.oldestReached, history.messages.count < 2_000 {
                Button("加载更早的消息") { model.refreshNow(older: true) }.disabled(model.busy)
            }
        }
        .searchable(text: $query, prompt: "搜索记录或发言人")
    }

    private var actions: some View {
        List {
            if let row = selected {
                Text(verbatim: row.preview).lineLimit(2).foregroundStyle(.secondary)
                if let id = row.roomID, model.connected {
                    if model.authorized {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(["❤️", "👍", "😂", "✨", "👀", "😮"], id: \.self) { emoji in
                                    Button(emoji) { model.react(id, emoji: emoji); dismiss() }
                                        .buttonStyle(.borderless).font(.title2).padding(ChogumiSpacing.xs)
                                }
                            }
                        }
                    } else {
                        NavigationLink("授权后回应消息") { List { authorization }.navigationTitle("组件独立授权") }
                    }
                    Button("回复", systemImage: "arrowshape.turn.up.left") { dismiss(); reply(row) }
                }
                if !row.mine && row.uid > 0 {
                    Button("提及 \(row.name)") { dismiss(); mention(row) }
                }
                Button("复制文字") { UIPasteboard.general.string = copyTextOf(row.content); dismiss() }
                let saved = model.notes.saved.contains(row.id)
                Button(saved ? "取消收藏" : "收藏") {
                    if saved { model.notes.saved.remove(row.id) } else { model.notes.saved.insert(row.id) }
                    dismiss()
                }
                if !row.mine && row.uid > 0 {
                    Button("在聊天室屏蔽", role: .destructive) {
                        if model.parent(model.notes.reply)?.uid == row.uid { model.notes.reply = nil }
                        model.notes.blocked.insert(row.uid)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct RoomStatus: View {
    let model: DollarsViewModel
    let media: RoomMedia
    let atBottom: Bool
    @Binding var previous: String?
    @Binding var target: String?
    let jump: (DollarsMessage) -> Void
    let mention: (DollarsMessage) -> Void
    @Environment(\.chogumiLoginGate) private var loginGate

    private var unread: [DollarsMessage] {
        let rows = model.rows
        guard let index = rows.firstIndex(where: { $0.id == model.notes.read }) else { return [] }
        return rows.suffix(from: index + 1).filter { !$0.mine }
    }

    var body: some View {
        VStack(spacing: ChogumiSpacing.xxs) {
            if model.notes.enhanced == true && !model.connected {
                HStack {
                    Text("组件暂时离线，使用原站收发")
                    Button("重连") { model.refreshNow() }
                }
            }
            if model.notes.pending != nil && !model.isSending {
                HStack {
                    Text(model.notes.rejected ? "未发出" : "尚未确认")
                    if model.notes.rejected {
                        Button("重新发送") { loginGate.run { model.send(retry: true) } }
                    } else {
                        Button("核对结果") { model.refreshNow() }
                    }
                    Button("结束跟踪") { model.notes.clearReceipt() }
                }
            }
            HStack {
                if let previous {
                    Button("回到刚才") { target = previous; self.previous = nil }
                }
                if !atBottom {
                    let newRows = unread
                    let mentions = newRows.filter(model.addressed)
                    if let first = mentions.first, model.notes.alerts != 2 {
                        Button("@ \(mentions.count) 条提及") { jump(first) }
                    }
                    Button(newRows.isEmpty || model.notes.alerts != 0 ? "回到最新" : "↓ \(newRows.count) 条新消息") {
                        previous = nil
                        target = model.rows.last?.id
                    }
                }
            }
            if let id = model.notes.reply {
                HStack {
                    Text(verbatim: model.parent(id).map { "回复 \($0.name)　\($0.preview)" } ?? "原消息暂不可用").lineLimit(2)
                    Spacer()
                    Button("取消回复", systemImage: "xmark") { model.notes.reply = nil }.labelStyle(.iconOnly)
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
        .padding(.horizontal, ChogumiSpacing.md)
        .font(ChogumiTypography.meta)
    }

    private func candidates(_ part: String) -> [DollarsMessage] {
        var ids: Set<Int> = []
        return Array(model.rows.reversed().filter {
            !$0.mine && $0.uid > 0 && (part.isEmpty || $0.name.localizedCaseInsensitiveContains(part)) && ids.insert($0.uid).inserted
        }.prefix(10))
    }
}
