import ChogumiModel
import ChogumiUI
import SwiftUI

@main
struct ChogumiApp: App {
    @UIApplicationDelegateAdaptor(ChogumiAppDelegate.self) private var appDelegate
    @State private var container = AppContainer.shared

    var body: some Scene {
        WindowGroup {
            AppRootView(container: container)
        }
        .backgroundTask(.appRefresh(SystemNotificationIdentifiers.backgroundRefreshTaskId)) {
            await container.handleBackgroundRefreshTask()
        }
        .backgroundTask(.appRefresh(WidgetShared.backgroundRefreshTaskId)) {
            await container.handleWidgetBackgroundRefreshTask()
        }
    }
}

/// 根场景视图：在 SwiftUI `View` 层级持有全应用唯一的 `AppRouter`，读取 `@Observable` 会话与偏好态，
/// 统一注入 `ChogumiUI` 环境依赖、主题与强调色，并在最顶层挂载全局唯一失败提示宿主。
private struct AppRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = AppRouter()
    let container: AppContainer

    var body: some View {
        RootView(container: container, router: router)
            .failureNoticeHost(container.failureNotices)
            .environment(container)
            .environment(\.chogumiImageProvider, container.imageDataProvider)
            .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
            .environment(\.chogumiAppTime, container.appTime)
            .environment(\.chogumiFailureNotices, container.failureNotices)
            .environment(\.chogumiLoginGate, container.makeLoginGate())
            .environment(\.chogumiBBCodeMaskStore, container.bbCodeMaskStore)
            .environment(\.chogumiBBCodeImageAspectCache, container.bbCodeImageAspectCache)
            .environment(\.chogumiRouter, router)
            .environment(\.chogumiRouteHandler, router.makeInAppRouteHandler())
            .environment(\.chogumiImageViewer, container.makeImageViewerHandler())
            .preferredColorScheme(container.preferredColorScheme)
            .tint(ChogumiColors.accent)
            .environment(\.chogumiThemePalette, container.themePalette)
            .task {
                container.start()
            }
            .onChange(of: container.features, initial: true) { _, features in
                if let features {
                    router.applyFeatures(features)
                }
            }
            .onChange(of: container.sessionState, initial: true) { _, state in
                router.applySessionState(state)
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                container.handleScenePhaseChange(isActive: phase == .active)
                if phase == .active {
                    container.appTime.startForegroundTicks()
                } else {
                    container.appTime.stopForegroundTicks()
                    let draftRepository = container.draftRepository
                    Task<Void, Never> {
                        _ = try? await draftRepository.flushPending()
                    }
                }
            }
            .onChange(of: container.pendingNotificationRouteToken, initial: true) { _, token in
                guard token != nil else { return }
                let intents = container.consumeNotificationRouteIntents()
                for intent in intents {
                    router.handleNotificationRouteIntent(intent)
                }
            }
            .onOpenURL { url in
                container.handleIncomingURL(url)
            }
    }
}
