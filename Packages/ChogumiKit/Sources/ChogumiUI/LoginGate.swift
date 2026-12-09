import SwiftUI

// MARK: - 编译期登录门保护动作

/// 已经过 `LoginGate` 包装的写操作值类型：构造方法限定在本文件内，
/// 共享组件接收该类型时无法被调用方误传未经登录门检查的原始闭包。
@MainActor
public struct GatedAction: Sendable {
    private let handler: @MainActor () -> Void

    fileprivate init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    /// 执行受登录门保护的操作。
    public func perform() {
        handler()
    }

    /// 函数调用语法糖，等价于 `perform()`。
    public func callAsFunction() {
        handler()
    }
}

/// 全应用统一的写操作登录门：已登录时放行操作，未登录时引导至登录入口。
@MainActor
public struct LoginGate: Sendable {
    public let isLoggedIn: Bool
    private let onRequireLogin: @MainActor () -> Void

    public nonisolated init(
        isLoggedIn: Bool,
        onRequireLogin: @escaping @MainActor () -> Void
    ) {
        self.isLoggedIn = isLoggedIn
        self.onRequireLogin = onRequireLogin
    }

    /// 立即执行操作；未登录时改为触发登录引导。
    public func run(_ action: @MainActor () -> Void) {
        if isLoggedIn {
            action()
        } else {
            onRequireLogin()
        }
    }

    /// 将原始写回调封装为 `GatedAction`，用于传给不感知登录态的共享子组件。
    public func guardAction(_ action: @escaping @MainActor () -> Void) -> GatedAction {
        let loggedIn = isLoggedIn
        let requireLogin = onRequireLogin
        return GatedAction {
            if loggedIn {
                action()
            } else {
                requireLogin()
            }
        }
    }
}

private struct ChogumiLoginGateKey: EnvironmentKey {
    static let defaultValue = LoginGate(isLoggedIn: false, onRequireLogin: {})
}

public extension EnvironmentValues {
    /// 全应用共享的写操作登录门；未注入环境默认按未登录拦截。
    var chogumiLoginGate: LoginGate {
        get { self[ChogumiLoginGateKey.self] }
        set { self[ChogumiLoginGateKey.self] = newValue }
    }
}

// MARK: - 未登录页克制引导视图

/// 个人页或收藏页在游客状态下的克制登录引导：语气温和、不强制登录，只提供单个液态玻璃登录按钮。
public struct SignInPrompt: View {
    public nonisolated static let defaultTitle = "同步你的追番与收藏"
    public nonisolated static let defaultMessage = "登录 bgm.tv 账号后可记录进度与收藏，游客状态仍可自由浏览。"
    public nonisolated static let defaultActionTitle = "登录账号"

    private let title: String
    private let message: String
    private let actionTitle: String
    private let onSignIn: @MainActor () -> Void

    public init(
        title: String = Self.defaultTitle,
        message: String = Self.defaultMessage,
        actionTitle: String = Self.defaultActionTitle,
        onSignIn: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.onSignIn = onSignIn
    }

    public var body: some View {
        PageStatusView(
            state: PageState<Never>.unauthenticated(
                PageStateCopy(
                    title: title,
                    message: message,
                    primaryActionTitle: actionTitle
                )
            ),
            onPrimaryAction: onSignIn
        )
    }
}
