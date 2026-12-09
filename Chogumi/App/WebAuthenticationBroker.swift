import AuthenticationServices
import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import UIKit

/// 系统浏览器 OAuth 授权调用结果：区分成功、用户主动关闭系统授权窗（静默）与授权失败。
nonisolated enum BrowserOAuthSignInOutcome: Equatable, Sendable {
    case authenticated
    case canceled
    case failed(Failure)
}

/// 基于系统原生 `ASWebAuthenticationSession` 的 bgm.tv 浏览器 OAuth 登录桥接器。
///
/// 回调 URL scheme 从 `AuthConfig.redirectURI` 推导，呈现锚点优先取前台活动 `UIWindowScene` 的 key window；
/// 支持任务取消时同步关闭授权页并清理会话，回调 URL 解析统一复用 `AuthAPI.parseOAuthCallbackURL(_:expectedRedirectURI:)`。
@MainActor
final class WebAuthenticationBroker {
    private enum SessionResult: Sendable {
        case callbackURL(URL)
        case userCanceled
        case failure(Failure)
    }

    private struct ActiveAuthentication {
        let id: UUID
        let session: ASWebAuthenticationSession
        let presentationProvider: WindowPresentationContextProvider
        let continuation: CheckedContinuation<SessionResult?, Never>
    }

    private let authRepository: AuthRepository
    private let authConfig: AuthConfig
    private var isSigningIn = false
    private var signingInState: String?
    private var activeAuthentication: ActiveAuthentication?

    init(authRepository: AuthRepository, authConfig: AuthConfig) {
        self.authRepository = authRepository
        self.authConfig = authConfig
    }

    /// 发起浏览器 OAuth 登录，并在拿到回调 URL 后委托 `AuthRepository` 完成核对、换码或错误归类。
    func signIn(prefersEphemeralSession: Bool = false) async throws(CancellationError) -> BrowserOAuthSignInOutcome {
        guard !isSigningIn, activeAuthentication == nil else {
            return .failed(.interrupted)
        }
        guard OAuthConfigLoader.isConfigured(authConfig),
              let callbackScheme = Self.callbackScheme(from: authConfig.redirectURI) else {
            return .failed(.http(status: 400, oauth: .invalidClient))
        }

        isSigningIn = true
        defer {
            signingInState = nil
            isSigningIn = false
        }

        let authorizeURLOutcome = try await storageOutcomeOf {
            try await self.authRepository.buildAuthorizeURL()
        }
        let authorizeURL: URL
        switch authorizeURLOutcome {
        case .success(let url):
            authorizeURL = url
        case .failed(let failure):
            return .failed(failure)
        }
        let attemptState = Self.oauthState(from: authorizeURL)
        signingInState = attemptState

        let sessionResult: SessionResult
        do {
            sessionResult = try await startSession(
                authorizeURL: authorizeURL,
                callbackScheme: callbackScheme,
                prefersEphemeralSession: prefersEphemeralSession
            )
        } catch {
            // 调用任务取消：走非取消清理立即作废本轮挂起 state，防止事后外部回调复用。
            await authRepository.invalidatePendingOAuthState(expectedState: attemptState)
            throw error
        }

        switch sessionResult {
        case .callbackURL(let callbackURL):
            let outcome: Outcome<Void>
            do {
                outcome = try await handleActiveSessionCallbackURL(callbackURL, expectedState: attemptState)
            } catch {
                await authRepository.invalidatePendingOAuthState(expectedState: attemptState)
                throw error
            }
            switch outcome {
            case .success:
                return .authenticated
            case .failed(let failure):
                await authRepository.invalidatePendingOAuthState(expectedState: attemptState)
                return .failed(failure)
            }
        case .userCanceled:
            await authRepository.invalidatePendingOAuthState(expectedState: attemptState)
            return .canceled
        case .failure(let failure):
            await authRepository.invalidatePendingOAuthState(expectedState: attemptState)
            return .failed(failure)
        }
    }

    /// 处理由系统 `.onOpenURL` 投递的外部 OAuth 回调地址：
    /// 成功换码更新会话，携带错误或伪造回调均交由 `AuthRepository` 核对 `state` 后安全交付登录页，绝不破坏有效 `state` 或已登录会话。
    func handleCallbackURL(_ url: URL) async throws(CancellationError) -> Outcome<Void> {
        if let signingInState, Self.oauthState(from: url) == signingInState,
           AuthAPI.parseOAuthCallbackURL(url, expectedRedirectURI: authConfig.redirectURI) != .notRedirectEndpoint {
            if let active = activeAuthentication {
                finishSession(id: active.id, callbackURL: url, error: nil)
                active.session.cancel()
            }
            return .success(())
        }
        switch AuthAPI.parseOAuthCallbackURL(url, expectedRedirectURI: authConfig.redirectURI) {
        case .notRedirectEndpoint, .invalid:
            return .success(())
        case .authorized(let code, let state):
            switch try await authRepository.handleOAuthCallbackResult(code: code, state: state) {
            case .authenticated, .ignored:
                return .success(())
            case .failed(let pending):
                return .failed(pending.reason)
            }
        case .error(let rawError, let state):
            if let pending = try await authRepository.handleOAuthCallbackErrorResult(error: rawError, state: state) {
                return .failed(pending.reason)
            }
            return .success(())
        }
    }

    /// 从 OAuth 授权地址或回调地址中提取非空 `state` 查询参数。
    nonisolated static func oauthState(from url: URL) -> String? {
        AuthAPI.oauthState(from: url)
    }

    /// 从 `AuthConfig.redirectURI` 提取注册的自定义 URL scheme（如 `chogumi`）。
    nonisolated static func callbackScheme(from redirectURI: String) -> String? {
        AuthAPI.callbackScheme(from: redirectURI)
    }

    // MARK: - Private

    private func handleActiveSessionCallbackURL(
        _ url: URL,
        expectedState: String?
    ) async throws(CancellationError) -> Outcome<Void> {
        switch AuthAPI.parseOAuthCallbackURL(url, expectedRedirectURI: authConfig.redirectURI) {
        case .notRedirectEndpoint:
            return .failed(.rejected(.loginCallbackMismatch))
        case .authorized(let code, let state):
            if let expectedState, state != expectedState {
                return .failed(.rejected(.loginCallbackMismatch))
            }
            switch try await authRepository.handleOAuthCallbackResult(code: code, state: state) {
            case .authenticated:
                return .success(())
            case .failed(let pending):
                _ = await authRepository.claimLoginError(pending)
                return .failed(pending.reason)
            case .ignored:
                return .failed(.rejected(.loginCallbackMismatch))
            }
        case .error(let rawError, let state):
            if let pending = try await authRepository.handleOAuthCallbackErrorResult(error: rawError, state: state) {
                _ = await authRepository.claimLoginError(pending)
                return .failed(pending.reason)
            }
            return .failed(.rejected(.loginCallbackMismatch))
        case .invalid(let state):
            if let expectedState, state == expectedState {
                if let pending = try await authRepository.handleOAuthCallbackErrorResult(error: nil, state: state) {
                    _ = await authRepository.claimLoginError(pending)
                    return .failed(pending.reason)
                }
                return .failed(.badResponse)
            }
            return .failed(.rejected(.loginCallbackMismatch))
        }
    }

    private func startSession(
        authorizeURL: URL,
        callbackScheme: String,
        prefersEphemeralSession: Bool
    ) async throws(CancellationError) -> SessionResult {
        if Task.isCancelled {
            throw CancellationError()
        }
        guard let anchor = Self.resolvePresentationAnchor() else {
            return .failure(.unknown)
        }

        let sessionID = UUID()
        let outcome: SessionResult? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: nil)
                    return
                }

                let provider = WindowPresentationContextProvider(anchor: anchor)
                let session = ASWebAuthenticationSession(
                    url: authorizeURL,
                    callback: .customScheme(callbackScheme)
                ) { [weak self] callbackURL, error in
                    Task { @MainActor [weak self] in
                        self?.finishSession(id: sessionID, callbackURL: callbackURL, error: error)
                    }
                }
                session.presentationContextProvider = provider
                session.prefersEphemeralWebBrowserSession = prefersEphemeralSession

                self.activeAuthentication = ActiveAuthentication(
                    id: sessionID,
                    session: session,
                    presentationProvider: provider,
                    continuation: continuation
                )

                if !session.start() {
                    self.finishSession(id: sessionID, callbackURL: nil, error: nil)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelSession(id: sessionID)
            }
        }

        guard let outcome else {
            throw CancellationError()
        }
        return outcome
    }

    private func finishSession(id: UUID, callbackURL: URL?, error: (any Error)?) {
        guard let active = activeAuthentication, active.id == id else { return }
        activeAuthentication = nil

        if let callbackURL {
            active.continuation.resume(returning: .callbackURL(callbackURL))
            return
        }
        if let authError = error as? ASWebAuthenticationSessionError,
           authError.code == .canceledLogin {
            active.continuation.resume(returning: .userCanceled)
            return
        }
        if let urlError = error as? URLError {
            active.continuation.resume(returning: .failure(FailureMapper.networkFailure(for: urlError)))
            return
        }
        active.continuation.resume(returning: .failure(.rejected(.loginFailed)))
    }

    private func cancelSession(id: UUID) {
        guard let active = activeAuthentication, active.id == id else { return }
        activeAuthentication = nil
        active.session.cancel()
        active.continuation.resume(returning: nil)
    }

    fileprivate static func activeKeyWindow() -> UIWindow? {
        let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let orderedScenes =
            windowScenes.filter { $0.activationState == .foregroundActive }
            + windowScenes.filter { $0.activationState == .foregroundInactive }
            + windowScenes.filter {
                $0.activationState != .foregroundActive && $0.activationState != .foregroundInactive
            }

        for scene in orderedScenes {
            if let keyWindow = scene.windows.first(where: \.isKeyWindow) {
                return keyWindow
            }
            if let visibleWindow = scene.windows.first(where: { !$0.isHidden }) {
                return visibleWindow
            }
            if let anyWindow = scene.windows.first {
                return anyWindow
            }
        }
        return nil
    }

    private static func resolvePresentationAnchor() -> UIWindow? {
        if let window = activeKeyWindow() {
            return window
        }
        let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = windowScenes.first(where: { $0.activationState == .foregroundActive })
            ?? windowScenes.first(where: { $0.activationState == .foregroundInactive })
            ?? windowScenes.first else {
            return nil
        }
        return UIWindow(windowScene: scene)
    }
}

@MainActor
private final class WindowPresentationContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let fallbackAnchor: ASPresentationAnchor

    init(anchor: ASPresentationAnchor) {
        self.fallbackAnchor = anchor
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        WebAuthenticationBroker.activeKeyWindow() ?? fallbackAnchor
    }
}
