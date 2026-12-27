import ChogumiModel
import ChogumiUI
import SwiftUI

/// 编辑已有消息用独立的临时文本，验证过期后再授权也保留修改，不借用发言草稿。
struct RoomRevision: View {
    let message: DollarsMessage
    let model: DollarsViewModel
    @State private var draft: String
    @State private var authorizing = false
    @State private var notices = FailureNoticeCenter()
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.chogumiLoginGate) private var loginGate

    init(message: DollarsMessage, model: DollarsViewModel) {
        self.message = message
        self.model = model
        _draft = State(initialValue: message.content)
    }

    private var stale: Bool { model.parent(message.roomID)?.id != message.id }
    private var canSave: Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.canManage(message) && model.authorized && !stale && !model.busy && !text.isEmpty && text != message.content
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("消息内容", text: $draft, axis: .vertical)
                        .lineLimit(3...12)
                        .focused($focused)
                        .disabled(model.busy)
                } footer: {
                    Text("只修改 Re:Dollars 中的消息。Bangumi 原站仍会保留原文。")
                }
                if stale {
                    Text("原消息已更改或不可用，请关闭后重新选择。").foregroundStyle(ChogumiColors.danger)
                } else if !model.authorized {
                    Button("重新授权") { authorizing = true }
                } else if !model.connected {
                    Button("重新连接 Re:Dollars") { model.refreshNow() }.disabled(model.busy)
                }
            }
            .navigationTitle("编辑消息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark", role: .cancel) { dismiss() }.disabled(model.busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", systemImage: "checkmark") {
                        loginGate.run {
                            model.revise(message, replacement: draft) { error in
                                if let error { model.reportComponent(error, to: notices) }
                                else { dismiss() }
                            }
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
        .presentationDetents([.medium, .large])
        .failureNoticeHost(notices)
        .onAppear { focused = true }
        .sheet(isPresented: $authorizing) {
            RoomSheet(page: .authorize, model: model, jump: { _ in })
        }
    }
}
