import ChogumiUI
import SwiftUI

/// 偏好和会话读取完成后挂载主壳。偏好读盘失败时提供内联重试。
struct RootView: View {
    let container: AppContainer
    let router: AppRouter

    var body: some View {
        switch container.preferencesState {
        case .pending:
            ChogumiCanvasBackdrop()

        case .ready:
            if container.sessionState == .initializing {
                ChogumiCanvasBackdrop()
            } else {
                LaunchFlowCoordinatorView(container: container) {
                    MainShellView(container: container, router: router)
                        .id(container.accountSession?.userId)
                }
            }

        case .failed(let failure):
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>
                ) {
                    Task {
                        await container.reloadPreferences()
                    }
                }
            }
        }
    }
}
