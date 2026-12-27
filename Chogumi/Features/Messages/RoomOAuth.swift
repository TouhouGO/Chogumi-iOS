import ChogumiModel
import ChogumiNetwork
import SwiftUI
import WebKit

/// RD 只支持由 Bangumi 页面打开的 window.opener 回传，必须用 WebKit 提供的窗口配置创建子窗口。
/// 主文档禁用网页自身的脚本，应用在独立脚本环境等待一次回传。授权页没有原生消息桥。
struct RoomOAuth: UIViewRepresentable {
    let bridge: WebSessionBridge
    let finish: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.center = CGPoint(x: host.bounds.midX, y: host.bounds.midY)
        spinner.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        spinner.startAnimating()
        host.addSubview(spinner)
        context.coordinator.spinner = spinner
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = bridge.makeIsolatedDataStore()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let opener = WKWebView(frame: .zero, configuration: configuration)
        opener.navigationDelegate = context.coordinator
        opener.uiDelegate = context.coordinator
        opener.isHidden = true
        host.addSubview(opener)
        context.coordinator.opener = opener
        opener.load(URLRequest(url: BangumiSite.webBaseURL, cachePolicy: .reloadIgnoringLocalCacheData))
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        weak var opener: WKWebView?
        weak var spinner: UIActivityIndicatorView?
        private weak var popup: WKWebView?
        private let request = DollarsOAuth()
        private var finish: ((String?) -> Void)?
        private var waiting = false

        init(finish: @escaping (String?) -> Void) { self.finish = finish }

        func stop() {
            finish = nil
            for view in [opener, popup].compactMap({ $0 }) {
                view.navigationDelegate = nil
                view.uiDelegate = nil
                view.stopLoading()
            }
        }

        private func complete(_ token: String? = nil) {
            guard let finish else { return }
            stop()
            finish(token?.isEmpty == false ? token : nil)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard finish != nil, let url = action.request.url else { return .cancel }
            if action.targetFrame == nil {
                return webView === opener && waiting && popup == nil && url == request.startURL ? .allow : .cancel
            }
            if action.targetFrame?.isMainFrame == false { return webView === popup ? .allow : .cancel }
            if webView === opener, !waiting, DollarsOAuth.isOpener(url) { return .allow }
            if webView === popup, DollarsOAuth.allows(url) { return .allow }
            complete()
            return .cancel
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            guard response.isForMainFrame else { return .allow }
            guard let url = response.response.url, response.canShowMIMEType,
                  let http = response.response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  webView === opener ? DollarsOAuth.isOpener(url) : DollarsOAuth.allows(url) else {
                complete()
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard finish != nil, waiting, webView === opener, action.sourceFrame.isMainFrame,
                  DollarsOAuth.isOpener(webView.url), action.request.url == request.startURL,
                  popup == nil, let host = webView.superview else { return nil }
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            let child = WKWebView(frame: host.bounds, configuration: configuration)
            child.navigationDelegate = self
            child.uiDelegate = self
            child.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(child)
            popup = child
            return child
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if webView === popup { spinner?.stopAnimating(); return }
            guard webView === opener, finish != nil, !waiting else { return }
            guard DollarsOAuth.isOpener(webView.url), let start = request.startURL else { return complete() }
            waiting = true
            webView.callAsyncJavaScript("""
                if (location.origin !== site) return null;
                const child = window.open(start, '_blank');
                if (!child) return null;
                return await new Promise(resolve => {
                    const finish = value => {
                        clearInterval(check);
                        window.removeEventListener('message', receive);
                        resolve(value);
                    };
                    const receive = event => {
                        const data = event.data;
                        if (event.source !== child || event.origin !== origin || !data ||
                            data.type !== 'rymk_auth' || data.state !== state) return;
                        finish(data.ok === true && typeof data.token === 'string' ? data.token : null);
                    };
                    const check = setInterval(() => { if (child.closed) finish(null); }, 500);
                    window.addEventListener('message', receive);
                });
                """, arguments: ["start": start.absoluteString, "site": BangumiSite.webBaseURL.absoluteString,
                                  "origin": DollarsOAuth.origin, "state": request.state],
                in: nil, in: .defaultClient) { [weak self] result in
                    guard let self, finish != nil else { return }
                    guard popup != nil, DollarsOAuth.isOpener(opener?.url),
                          case .success(let value) = result else { return complete() }
                    complete(value as? String)
                }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { complete() }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { complete() }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { complete() }
    }
}
