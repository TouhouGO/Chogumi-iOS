import ChogumiNetwork
import ChogumiUI
import SwiftUI

/// 站内缺少网页会话时使用同一重认证动作。每个页面仍提供自己的网页目的地。
struct WebSessionRecoveryStage: View {
    let container: AppContainer
    let openInBrowser: @MainActor () -> Void

    var body: some View {
        let canReauthenticate = container.isOAuthConfigured
        PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
            PageStatusView(
                state: PageState<Never>.serverUnavailable(.webSessionRequired),
                primaryActionTitle: canReauthenticate ? "用账号密码登录" : "在浏览器中查看",
                secondaryActionTitle: canReauthenticate ? "在浏览器中查看" : nil,
                onPrimaryAction: {
                    if canReauthenticate {
                        container.requestLogin(allowWhenAuthenticated: true)
                    } else {
                        openInBrowser()
                    }
                },
                onSecondaryAction: canReauthenticate ? openInBrowser : nil
            )
        }
    }
}

extension View {
    func webSessionRecoveryAlert(isPresented: Binding<Bool>, container: AppContainer) -> some View {
        modifier(WebSessionRecoveryAlert(isPresented: isPresented, container: container))
    }
}

private struct WebSessionRecoveryAlert: ViewModifier {
    @Binding var isPresented: Bool
    let container: AppContainer
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert("编辑资料需要网页会话", isPresented: $isPresented) {
            if container.isOAuthConfigured {
                Button("用账号密码登录") { container.requestLogin(allowWhenAuthenticated: true) }
            }
            Button("在浏览器中编辑") { openURL(BgmWeb.accountSettingsURL) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("可在 Bangumi 网页设置中修改昵称、签名、自我介绍和头像。")
        }
    }
}
