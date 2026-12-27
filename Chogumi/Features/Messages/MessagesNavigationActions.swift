import ChogumiModel
import SwiftUI

/// 统一消息中心与站内短信对话页的强类型导航动作表（解耦业务视图与 `AppRouter`）。
struct MessagesNavigationActions: Sendable {
    var onOpenRoute: @MainActor @Sendable (InAppRoute) -> Void = { _ in }
    var onOpenUser: @MainActor @Sendable (String) -> Void = { _ in }
    var onOpenPmConversation: @MainActor @Sendable (Int) -> Void = { _ in }
    var onOpenPmPeer: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onPop: @MainActor @Sendable () -> Void = {}
    var onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?

    @MainActor
    func openExternal(_ url: URL, fallback: OpenURLAction) {
        if let onOpenExternalURL {
            onOpenExternalURL(url)
        } else {
            fallback(url)
        }
    }

    static let noop = MessagesNavigationActions()
}
