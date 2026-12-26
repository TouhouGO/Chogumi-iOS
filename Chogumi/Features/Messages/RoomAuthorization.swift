import ChogumiUI
import SwiftUI

struct RoomAuthorization: View {
    let model: DollarsViewModel
    @State private var token = ""
    @State private var showOAuth = false
    @State private var verification: Task<Void, Never>?
    @State private var notices = FailureNoticeCenter()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.chogumiLoginGate) private var loginGate

    var body: some View {
        Form {
            if model.authorized {
                Section {
                    Button("解除组件授权", role: .destructive) { model.logout() }
                } footer: {
                    Text("只清除本次聊天室的组件令牌。要撤销网站授权，请在 Bangumi 管理已授权的应用。")
                }
            } else {
                Section {
                    Button("使用 Bangumi 授权") { loginGate.run { showOAuth = true } }
                        .disabled(model.busy)
                } footer: {
                    Text("在独立网页中授权给 auth.ry.mk。请使用当前 Bangumi 账号，确认授权范围后再继续。")
                }
                Section {
                    SecureField("Re:Dollars 专用令牌", text: $token)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .disabled(verification != nil)
                    Button("验证身份") {
                        verify(token.trimmingCharacters(in: .whitespacesAndNewlines), oauth: false)
                    }
                    .disabled(model.busy || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("或使用组件令牌")
                } footer: {
                    Text("授权后可回应消息，编辑或撤回自己的消息。令牌只在本次聊天室保留。请勿输入 Bangumi 令牌或 Cookie。")
                }
                if verification != nil { ProgressView("正在验证身份") }
            }
        }
        .failureNoticeHost(notices)
        .onDisappear { verification?.cancel() }
        .sheet(isPresented: $showOAuth) {
            NavigationStack {
                RoomOAuth(bridge: model.webSessionBridge) { credential in
                    guard showOAuth else { return }
                    showOAuth = false
                    if let credential { verify(credential, oauth: true) }
                    else { notices.post(failure: .badResponse, message: "授权未完成，请重试或使用组件令牌。") }
                }
                .navigationTitle("Bangumi 授权")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", systemImage: "xmark", role: .cancel) { showOAuth = false }
                    }
                }
            }
        }
    }

    private func verify(_ value: String, oauth: Bool) {
        guard verification == nil else { return }
        loginGate.run {
            verification = Task {
                defer { verification = nil }
                do {
                    if let error = try await model.authorize(value, oauth: oauth) {
                        if error == .badResponse {
                            notices.post(failure: error, message: "请确认授权账号与当前账号一致，或检查组件令牌。")
                        } else {
                            model.reportComponent(error, to: notices)
                        }
                    } else {
                        token = ""
                        dismiss()
                    }
                } catch { return }
            }
        }
    }
}
