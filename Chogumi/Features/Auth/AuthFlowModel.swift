import ChogumiData
import ChogumiModel
import Foundation
import Observation

/// 登录输入面板模式：主路径为账号密码 + 图片验证码，次级路径可切至手动 Access Token。
nonisolated enum LoginPanelMode: Equatable, Sendable {
    case password
    case token
}

/// 登录表单与前置检查的强类型校验状态（与服务端 `Failure` 严格隔离，仅在视图渲染边界转为展示文案）。
nonisolated enum AuthValidationIssue: Equatable, Sendable {
    case missingOAuthConfig
    case emptyEmail
    case emptyPassword
    case emptyCaptcha
    case captchaPreparing
    case emptyAccessToken

    var displayMessage: String {
        switch self {
        case .missingOAuthConfig:
            "尚未配置 OAuth 应用凭据，请改用 Access Token 登录"
        case .emptyEmail:
            "请输入邮箱地址"
        case .emptyPassword:
            "请输入密码"
        case .emptyCaptcha:
            "请输入验证码"
        case .captchaPreparing:
            "正在准备验证码，请稍候"
        case .emptyAccessToken:
            "请输入 Access Token"
        }
    }
}

/// 认证流程状态机：统一编排账号密码、浏览器 OAuth 与 Access Token 三路真实登录及任务取消清理。
@Observable
@MainActor
final class AuthFlowModel {
    var isPanelExpanded = false
    var isMoreMenuExpanded = false
    var panelMode: LoginPanelMode

    var email = ""
    var password = ""
    var isPasswordRevealed = false
    var captcha = ""
    var accessToken = ""

    private(set) var captchaState: Load<PasswordCaptcha> = .pending

    private(set) var isSubmitting = false
    private(set) var authFailure: Failure?
    private(set) var validationIssue: AuthValidationIssue?
    private(set) var lastRawError: (any Error)?

    @ObservationIgnored private let container: AppContainer
    @ObservationIgnored private var captchaTask: Task<Void, Never>?
    @ObservationIgnored private var submitTask: Task<Void, Never>?
    @ObservationIgnored private var loginErrorTask: Task<Void, Never>?
    @ObservationIgnored private var captchaGeneration: UInt64 = 0
    @ObservationIgnored private var submitGeneration: UInt64 = 0

    init(container: AppContainer) {
        self.container = container
        self.panelMode = container.isOAuthConfigured ? .password : .token
    }

    isolated deinit {
        captchaTask?.cancel()
        submitTask?.cancel()
        loginErrorTask?.cancel()
    }

    /// 订阅并按身份领取仓库待交付的登录失败（包含经系统 `.onOpenURL` 到达的浏览器 OAuth 回调失败）。
    func startObservingLoginErrors() {
        guard loginErrorTask == nil else { return }
        let authRepository = container.authRepository
        loginErrorTask = Task { [weak self] in
            let stream = await authRepository.loginErrors()
            for await pending in stream {
                guard !Task.isCancelled, let self else { break }
                guard let pending else { continue }
                if await authRepository.claimLoginError(pending) {
                    self.setAuthFailure(pending.reason)
                }
            }
            if let self {
                self.loginErrorTask = nil
            }
        }
    }

    /// 退出登录页且仍未登录时，放弃本轮未交付的失败与挂起浏览器授权 `state`，避免旧提示带到下一次打开登录页。
    func abandonIfUnauthenticated() {
        guard !container.isAuthenticated else { return }
        let authRepository = container.authRepository
        Task {
            await authRepository.abandonLogin()
        }
    }

    var isOAuthConfigured: Bool {
        container.isOAuthConfigured
    }

    var isCaptchaPending: Bool {
        if case .pending = captchaState {
            return true
        }
        return false
    }

    /// 按需加载首张图片验证码（仅当已配置 OAuth 凭据且当前未就绪、无在途加载时发起）。
    func loadCaptchaIfNeeded() {
        guard container.isOAuthConfigured else {
            cancelCaptchaLoad()
            return
        }
        guard captchaState.valueOrNil == nil, captchaTask == nil else { return }
        startCaptchaRefresh(resetAttempt: false)
    }

    /// 展开底部主登录面板：已配置 OAuth 凭据时进入账号密码模式并预加载验证码；
    /// 未配置凭据的默认构建直接进入 Access Token 模式，避免用户输入后才发现无法完成 OAuth 换码。
    func openPrimaryPanel() {
        guard !(isSubmitting && !isPanelExpanded) else { return }
        clearAuthFeedback()
        isMoreMenuExpanded = false
        if container.isOAuthConfigured {
            panelMode = .password
            isPanelExpanded = true
            loadCaptchaIfNeeded()
        } else {
            panelMode = .token
            isPanelExpanded = true
        }
    }

    /// 刷新图片验证码（已存在会话上下文时复用当前 `LoginAttempt`，否则新建一轮网页登录上下文）。
    func refreshCaptcha(resetAttempt: Bool = false) {
        guard container.isOAuthConfigured else {
            cancelCaptchaLoad()
            setValidationIssue(.missingOAuthConfig)
            return
        }
        startCaptchaRefresh(resetAttempt: resetAttempt)
    }

    /// 切入手动 Access Token 输入模式并展开底部主面板。
    func switchToTokenMode() {
        guard !isSubmitting else { return }
        clearAuthFeedback()
        isMoreMenuExpanded = false
        panelMode = .token
        isPanelExpanded = true
    }

    /// 处理左上角返回键：先逐层收起二级菜单或已展开面板，完全折叠后才执行页面关闭回调。
    func handleBackAction(onDismiss: () -> Void) {
        if isMoreMenuExpanded {
            isMoreMenuExpanded = false
            return
        }
        if isPanelExpanded {
            collapsePanel()
            return
        }
        cancelAll()
        onDismiss()
    }

    /// 收起展开中的输入面板并取消未完成的登录请求（保留当前 `panelMode` 以免收起动画途中断层跳变）。
    func collapsePanel() {
        cancelSubmission()
        isPanelExpanded = false
        isMoreMenuExpanded = false
        isPasswordRevealed = false
        clearAuthFeedback()
    }

    /// 取消全部后台验证码、登录与错误订阅任务（用于视图消失清理）。
    func cancelAll() {
        cancelCaptchaLoad()
        cancelSubmission()
        loginErrorTask?.cancel()
        loginErrorTask = nil
    }

    /// 校验 OAuth 凭据配置、邮箱、密码与验证码并提交网页账号密码登录；失败后保留强类型 `Failure` 并自动刷新失效验证码。
    func submitPasswordLogin() {
        guard !isSubmitting else { return }
        guard container.isOAuthConfigured else {
            setValidationIssue(.missingOAuthConfig)
            return
        }

        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCaptcha = captcha.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedEmail.isEmpty else {
            setValidationIssue(.emptyEmail)
            return
        }
        guard !password.isEmpty else {
            setValidationIssue(.emptyPassword)
            return
        }
        guard !trimmedCaptcha.isEmpty else {
            setValidationIssue(.emptyCaptcha)
            return
        }
        guard let payload = captchaState.valueOrNil else {
            if case .failed = captchaState {
                clearAuthFeedback()
                startCaptchaRefresh(resetAttempt: false)
            } else {
                setValidationIssue(.captchaPreparing)
                loadCaptchaIfNeeded()
            }
            return
        }

        clearAuthFeedback()
        isSubmitting = true
        submitGeneration &+= 1
        let generation = submitGeneration
        let authRepository = container.authRepository
        let rawPassword = password
        let attempt = payload.attempt

        submitTask?.cancel()
        submitTask = Task { [weak self] in
            defer {
                if let self, self.submitGeneration == generation {
                    self.isSubmitting = false
                    self.submitTask = nil
                }
            }
            let result: LoginAttemptResult
            do {
                result = try await authRepository.loginWithPasswordResult(
                    attempt: attempt,
                    email: trimmedEmail,
                    password: rawPassword,
                    captcha: trimmedCaptcha
                )
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.submitGeneration == generation else { return }
                self.setAuthFailure((error as? Failure) ?? .unknown, rawError: error)
                return
            }

            guard !Task.isCancelled, let self, self.submitGeneration == generation else { return }
            if case .failed(let pending) = result {
                _ = await authRepository.claimLoginError(pending)
                guard !Task.isCancelled, self.submitGeneration == generation else { return }
                let failure = pending.reason
                self.setAuthFailure(failure)
                self.captcha = ""
                if failure != .offline {
                    let shouldResetAttempt = Self.shouldResetLoginAttempt(after: failure)
                    self.startCaptchaRefresh(resetAttempt: shouldResetAttempt)
                }
            }
        }
    }

    /// 发起系统浏览器 OAuth 授权；未配置凭据时给出克制引导，用户主动关闭系统授权窗保持静默。
    func signInWithBrowserOAuth() {
        guard !isSubmitting else { return }
        isMoreMenuExpanded = false

        guard container.isOAuthConfigured else {
            setValidationIssue(.missingOAuthConfig)
            return
        }

        clearAuthFeedback()
        isSubmitting = true
        submitGeneration &+= 1
        let generation = submitGeneration
        let broker = container.webAuthenticationBroker

        submitTask?.cancel()
        submitTask = Task { [weak self] in
            defer {
                if let self, self.submitGeneration == generation {
                    self.isSubmitting = false
                    self.submitTask = nil
                }
            }
            let outcome: BrowserOAuthSignInOutcome
            do {
                outcome = try await broker.signIn()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.submitGeneration == generation else { return }
                self.setAuthFailure((error as? Failure) ?? .unknown, rawError: error)
                return
            }

            guard !Task.isCancelled, let self, self.submitGeneration == generation else { return }
            switch outcome {
            case .authenticated, .canceled:
                break
            case .failed(let failure):
                self.setAuthFailure(failure)
            }
        }
    }

    /// 使用手动填写的 Access Token 登录，并保留强类型 `Failure` 供渲染层内联展示。
    func submitAccessToken() {
        guard !isSubmitting else { return }

        let trimmedToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            setValidationIssue(.emptyAccessToken)
            return
        }

        clearAuthFeedback()
        isSubmitting = true
        submitGeneration &+= 1
        let generation = submitGeneration
        let authRepository = container.authRepository

        submitTask?.cancel()
        submitTask = Task { [weak self] in
            defer {
                if let self, self.submitGeneration == generation {
                    self.isSubmitting = false
                    self.submitTask = nil
                }
            }
            let result: LoginAttemptResult
            do {
                result = try await authRepository.loginWithTokenResult(trimmedToken)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.submitGeneration == generation else { return }
                self.setAuthFailure((error as? Failure) ?? .unknown, rawError: error)
                return
            }

            guard !Task.isCancelled, let self, self.submitGeneration == generation else { return }
            if case .failed(let pending) = result {
                _ = await authRepository.claimLoginError(pending)
                guard !Task.isCancelled, self.submitGeneration == generation else { return }
                self.setAuthFailure(pending.reason)
            }
        }
    }

    // MARK: - Private

    private func clearAuthFeedback() {
        authFailure = nil
        validationIssue = nil
        lastRawError = nil
    }

    private func setAuthFailure(_ failure: Failure, rawError: (any Error)? = nil) {
        validationIssue = nil
        authFailure = failure
        lastRawError = rawError
    }

    private func setValidationIssue(_ issue: AuthValidationIssue) {
        authFailure = nil
        lastRawError = nil
        validationIssue = issue
    }

    private func startCaptchaRefresh(resetAttempt: Bool) {
        let reusedAttempt = resetAttempt ? nil : captchaState.valueOrNil?.attempt
        cancelCaptchaLoad()
        captchaState = .pending

        let generation = captchaGeneration
        let authRepository = container.authRepository

        captchaTask = Task { [weak self] in
            defer {
                if let self, self.captchaGeneration == generation {
                    self.captchaTask = nil
                }
            }
            let outcome: Outcome<PasswordCaptcha>
            do {
                outcome = try await authRepository.passwordCaptcha(attempt: reusedAttempt)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.captchaGeneration == generation else { return }
                self.lastRawError = error
                self.captchaState = .failed((error as? Failure) ?? .unknown)
                return
            }

            guard !Task.isCancelled, let self, self.captchaGeneration == generation else { return }
            self.captchaState = outcome.toLoad()
            if case .success = outcome {
                self.lastRawError = nil
                if self.validationIssue == .captchaPreparing {
                    self.validationIssue = nil
                }
            }
        }
    }

    private func cancelCaptchaLoad() {
        captchaGeneration &+= 1
        captchaTask?.cancel()
        captchaTask = nil
    }

    private func cancelSubmission() {
        submitGeneration &+= 1
        submitTask?.cancel()
        submitTask = nil
        isSubmitting = false
    }

    private nonisolated static func shouldResetLoginAttempt(after failure: Failure) -> Bool {
        switch failure {
        case .rejected(.loginCaptchaWrong), .rejected(.loginCredentialsWrong):
            false
        default:
            true
        }
    }
}
