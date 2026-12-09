import Foundation

/// 错误体或授权回调中可识别的 OAuth / p1 错误码（`error` / `code` 字段，大小写不定）。
public enum OAuthError: String, Sendable, Equatable, CaseIterable {
    case invalidGrant = "invalid_grant"
    case invalidClient = "invalid_client"
    case invalidRequest = "invalid_request"
    case unauthorized = "unauthorized"
    case accessDenied = "access_denied"

    public static func of(_ code: String?) -> OAuthError? {
        guard let code, !code.isEmpty else { return nil }
        let normalized = code.lowercased()
        if let direct = Self.allCases.first(where: { $0.rawValue == normalized }) {
            return direct
        }
        switch normalized {
        case "invalid_authorization_code",
             "invalid_refresh_token":
            return .invalidGrant
        case "invalid_client_id",
             "invalid_client_secret",
             "app_nonexistence":
            return .invalidClient
        case "redirect_uri_mismatch",
             "invalid_response_type",
             "missing_authorization_code",
             "missing_refresh_token",
             "invalid_grant_type":
            return .invalidRequest
        default:
            return nil
        }
    }
}

/// OAuth 授权回调 `?error=...` → 失败原因（网页授权与浏览器回调共用）：
/// 只有能给出专门提示的 OAuth 错误码映射为对应状态码的 `Failure.http`，其余落回 `Failure.badResponse`。
public func oauthCallbackFailure(_ error: String?) -> Failure {
    switch OAuthError.of(error) {
    case .accessDenied:
        .http(status: 403, oauth: .accessDenied)
    case .invalidClient:
        .http(status: 400, oauth: .invalidClient)
    case .invalidGrant:
        .http(status: 400, oauth: .invalidGrant)
    case .invalidRequest, .unauthorized, nil:
        .badResponse
    }
}

/// 业务规则明确拒绝操作的原因。
public enum RejectReason: Sendable, Equatable, CaseIterable {
    /// 操作需要 bgm.tv 网页会话，当前未保存、无法解密、网页已登出或账号不一致。
    case webLoginRequired
    /// 当前登录授权缺少接口要求的权限范围（p1 缺 `<read|write>:<domain>`，或 v0 回 `insufficient token scope`），退出后重新登录才能补齐。
    case tokenScopeMissing
    /// 浏览器 OAuth 回调的 `state` 与当前登录流程不匹配或已被消费。
    case loginCallbackMismatch
    /// 人机验证未通过（`CAPTCHA_ERROR`）。
    case verificationFailed
    /// 非公开小组仅成员可发帖或回复（`NOT_JOIN_PRIVATE_GROUP_ERROR`）。
    case groupMembersOnly
    /// 发言类写接口被拒绝（HTTP 403）。
    case postingNotAllowed
    /// 编辑楼层写接口被拒绝（HTTP 403）。
    case editNotAllowed
    /// 接口返回 5xx 后改走网页会话补偿仍未生效，需由用户在网页端完成。
    case webFallbackUnavailable
    /// 账号密码登录时图片验证码输入错误。
    case loginCaptchaWrong
    /// 账号密码登录时邮箱或密码错误。
    case loginCredentialsWrong
    /// 账号密码登录失败次数过多被站点暂时限制。
    case loginTooManyAttempts
    /// 账号密码登录失败且网页未给出更具体原因。
    case loginFailed
    /// 网页移除收藏执行后回读仍未生效，需前往网页端操作。
    case subjectUncollectUnavailable
    /// 服务端明确拒绝当前账号修改 NSFW 偏好，未说明具体的资格限制。
    case nsfwSettingNotAllowed
    /// 个人设置表单不可用或提交后回读未生效，需前往网页端修改。
    case privacySettingUnavailable
    /// 解除好友接口 5xx 且网页补偿未生效，需前往网页端操作。
    case unfriendUnavailable
    /// 绝交 / 取消绝交接口 5xx 且网页补偿未生效，需前往网页端操作。
    case blockUnavailable
    /// 删除动态接口 5xx 且网页补偿未生效，需前往网页端操作。
    case timelineDeleteUnavailable
    /// 回复接口 5xx 且网页回复补偿未生效，需前往网页端回复。
    case replyUnavailable
    /// 网页加入或退出小组操作未找到对应链接或回读未生效，需前往网页端操作。
    case groupMembershipUnavailable
    /// 取消收藏角色/人物接口 5xx 且网页补偿未生效，需前往网页端操作。
    case monoUncollectUnavailable
    /// 取消收藏目录接口 5xx 且网页补偿未生效，需前往网页端操作。
    case indexUncollectUnavailable
    /// 站内短信收件人不存在。
    case pmReceiverNotFound
    /// 站内短信未能发出。
    case pmNotSent
    /// 删除站内短信后回读仍存在，需前往网页端操作。
    case pmDeleteUnavailable
    /// 目录重排所需写入条数超出当前账号 5 分钟 15 次编辑配额，未发起部分写入。
    case indexEditQuotaExceeded
    /// 下载的应用更新安装包与发布清单 SHA-256 摘要不一致，损坏文件已清理。
    case updatePackageMismatch
    /// 当前构建没有应用更新源。
    case updateSourceUnavailable
}

/// 领域层与数据层传递的失败类型；界面展示文案由 `ChogumiUI` 统一映射。
public enum Failure: Error, Sendable, Equatable {
    case offline
    case timeout
    case interrupted
    case http(status: Int, oauth: OAuthError? = nil)
    case storage
    case badResponse
    case notLoggedIn
    case sessionChanged
    case rejected(RejectReason)
    case unknown

    /// 请求已发出但未收到完整响应（超时或传输中断），服务端可能已经处理。
    /// 只读请求可安全重试，写操作不能按「未发出」处理。
    public var mayHaveReachedServer: Bool {
        self == .timeout || self == .interrupted
    }

    public var isServerError: Bool {
        if case .http(let status, _) = self {
            return (500...599).contains(status)
        }
        return false
    }
}
