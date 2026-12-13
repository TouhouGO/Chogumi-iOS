import ChogumiNetwork
import ChogumiUI
import SwiftUI
import WebKit

// MARK: - 共享人机验证面板（Cloudflare Turnstile 可见组件，供全部新发帖、评论回复与发动态共用）

/// 发新帖、发表回复与发动态前的人机验证（Cloudflare Turnstile）：
/// - 在可见面板内直接挂载 Bangumi 官方站点密钥组件（`https://next.bgm.tv/turnstile`），由用户亲自完成校验；
/// - 经 `container.webSessionBridge.makeDataStore()` 与 `NetworkConstants.webUserAgent` 统一网络通道，
///   且 `WKScriptMessageHandler` 严格校验 `isMainFrame` 与 `next.bgm.tv` 源，拒绝第三方 iframe 消息；
/// - 加载失败或网络异常时显示可重试态，取消或交互下滑收起均确定性复位待发状态，绝不静默跳过或绕过校验。
struct TurnstileChallengeSheet: View {
    let container: AppContainer
    let onVerified: @MainActor (String) -> Void
    let onCancel: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var attempt = 0
    @State private var didFail = false
    @State private var isLoadingWidget = true
    @State private var didFinishSession = false

    var body: some View {
        NavigationStack {
            VStack(spacing: ChogumiSpacing.lg) {
                Text(verbatim: "提交前请完成下方人机验证。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                if didFail {
                    VStack(spacing: ChogumiSpacing.md) {
                        Text(verbatim: "无法加载验证组件，请检查网络后重试。")
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .multilineTextAlignment(.center)

                        ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .glass) {
                            didFail = false
                            isLoadingWidget = true
                            attempt += 1
                        }
                    }
                    .padding(.vertical, ChogumiSpacing.sm)
                } else {
                    ZStack {
                        TurnstileWebWidgetView(
                            isDark: colorScheme == .dark,
                            makeDataStore: { container.webSessionBridge.makeDataStore() },
                            onLoaded: {
                                isLoadingWidget = false
                            },
                            onVerified: { token in
                                guard !didFinishSession else { return }
                                didFinishSession = true
                                onVerified(token)
                            },
                            onFailed: {
                                isLoadingWidget = false
                                didFail = true
                            }
                        )
                        .id("\(attempt)-\(colorScheme == .dark)")
                        .frame(
                            width: TurnstileChallengeMessage.widgetFrameWidth,
                            height: TurnstileChallengeMessage.widgetFrameHeight
                        )

                        if isLoadingWidget {
                            ProgressView()
                                .controlSize(.regular)
                                .tint(ChogumiColors.inkSecondary)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(
                        minHeight: TurnstileChallengeMessage.widgetFrameHeight
                    )
                    .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, ChogumiSpacing.lg)
            .padding(.top, ChogumiSpacing.md)
            .padding(.bottom, ChogumiSpacing.lg)
            .chogumiCanvasBackground()
            .navigationTitle("人机验证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        notifyCancelIfNeeded()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "取消"))
                }
            }
        }
        .presentationDetents([.height(250)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
        .onDisappear {
            notifyCancelIfNeeded()
        }
    }

    private func notifyCancelIfNeeded() {
        guard !didFinishSession else { return }
        didFinishSession = true
        onCancel()
    }
}

private struct TurnstileWebWidgetView: UIViewRepresentable {
    let isDark: Bool
    let makeDataStore: @MainActor () -> WKWebsiteDataStore
    let onLoaded: @MainActor () -> Void
    let onVerified: @MainActor (String) -> Void
    let onFailed: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onLoaded: onLoaded,
            onVerified: onVerified,
            onFailed: onFailed
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        let weakProxy = WeakTurnstileMessageProxy(coordinator: context.coordinator)
        controller.add(weakProxy, name: TurnstileChallengeMessage.bridgeName)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = makeDataStore()
        config.userContentController = controller
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = NetworkConstants.webUserAgent
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        let baseURL = URL(string: TurnstileChallengeMessage.pageURL)
        webView.loadHTMLString(
            TurnstileChallengeMessage.htmlDocument(isDark: isDark),
            baseURL: baseURL
        )
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onLoaded = onLoaded
        context.coordinator.onVerified = onVerified
        context.coordinator.onFailed = onFailed
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(
            forName: TurnstileChallengeMessage.bridgeName
        )
        uiView.stopLoading()
    }

    /// 弱引用桥接，打破 `WKUserContentController` 强持有 `WKScriptMessageHandler` 的循环引用。
    private final class WeakTurnstileMessageProxy: NSObject, WKScriptMessageHandler {
        private weak var coordinator: Coordinator?

        init(coordinator: Coordinator) {
            self.coordinator = coordinator
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            coordinator?.handleScriptMessage(message)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var onLoaded: @MainActor () -> Void
        var onVerified: @MainActor (String) -> Void
        var onFailed: @MainActor () -> Void
        private var isCompleted = false

        init(
            onLoaded: @escaping @MainActor () -> Void,
            onVerified: @escaping @MainActor (String) -> Void,
            onFailed: @escaping @MainActor () -> Void
        ) {
            self.onLoaded = onLoaded
            self.onVerified = onVerified
            self.onFailed = onFailed
        }

        func handleScriptMessage(_ message: WKScriptMessage) {
            guard !isCompleted else { return }
            let payload = message.body as? String
            let parsed = TurnstileChallengeMessage.parse(
                data: payload,
                isMainFrame: message.frameInfo.isMainFrame,
                originHost: message.frameInfo.securityOrigin.host
            )
            switch parsed {
            case .verified(let token):
                isCompleted = true
                onVerified(token)
            case .failed:
                isCompleted = true
                onFailed()
            case nil:
                break
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            // 禁止新窗口外链与主 frame 跳离验证页，子 frame（Cloudflare 内部 iframe）正常放行。
            guard let targetFrame = navigationAction.targetFrame else {
                return .cancel
            }
            if targetFrame.isMainFrame {
                if let url = navigationAction.request.url,
                   url.absoluteString == TurnstileChallengeMessage.pageURL || url.absoluteString == "about:blank" {
                    return .allow
                }
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoaded()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            guard !isCompleted else { return }
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled { return }
            onFailed()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            guard !isCompleted else { return }
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled { return }
            onFailed()
        }
    }
}
