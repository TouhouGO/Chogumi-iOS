import ChogumiUI
import SwiftUI

/// 在常驻主壳上呈现全屏登录，并根据物理视口和安全区对齐原墙与表单。
struct LaunchFlowCoordinatorView<MainContent: View>: View {
    let container: AppContainer
    @ViewBuilder let mainContent: () -> MainContent

    @State private var fullViewportRect: CGRect = .zero
    @State private var safeStageRect: CGRect = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLoginPresented: Bool {
        container.isLoginPresentationRequested
    }

    private var fullViewportHeight: CGFloat {
        fullViewportRect.height
    }

    private var containerSafeAreaInsets: EdgeInsets {
        CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(
            fullViewportRect: fullViewportRect,
            safeStageRect: safeStageRect
        )
    }

    private var loginTransition: AnyTransition {
        CoverWallMotionPolicy.loginPresentationTransition(
            reducedMotion: reduceMotion,
            viewportHeight: fullViewportHeight
        )
    }

    private var loginAnimation: Animation? {
        ChogumiMotion.resolved(
            isLoginPresented ? ChogumiMotion.enter : ChogumiMotion.exit,
            reducedMotion: reduceMotion
        )
    }

    var body: some View {
        ZStack {
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { newRect in
                    if newRect.width > 0, newRect.height > 0 {
                        fullViewportRect = newRect
                    }
                }
                .ignoresSafeArea()

            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { newRect in
                    if newRect.width > 0, newRect.height > 0 {
                        safeStageRect = newRect
                    }
                }
                .ignoresSafeArea(.keyboard)

            mainContent()
                .allowsHitTesting(!isLoginPresented)
                .accessibilityHidden(isLoginPresented)

            ZStack {
                if isLoginPresented {
                    LoginScreen(
                        container: container,
                        containerSafeAreaInsets: containerSafeAreaInsets,
                        fullViewportRect: fullViewportRect,
                        startsWithProductIntro: container.loginStartsWithProductIntro
                    ) {
                        container.dismissLogin()
                    }
                    .transition(loginTransition)
                }
            }
            .allowsHitTesting(isLoginPresented)
            .ignoresSafeArea(.all)
            .zIndex(1)
        }
        .animation(loginAnimation, value: isLoginPresented)
        .onChange(of: container.isAuthenticated, initial: true) { _, authenticated in
            if authenticated,
               container.isLoginPresentationRequested,
               !container.allowsAuthenticatedLoginPresentation {
                container.dismissLogin()
            }
        }
    }
}
