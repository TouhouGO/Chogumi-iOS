import ChogumiModel
import Foundation

public extension Failure {
    /// 全应用唯一的失败原因 → 用户提示文案映射。
    var userMessage: String {
        switch self {
        case .offline:
            return "当前无网络连接，请检查网络设置"
        case .timeout:
            return "网络请求超时，请稍后重试"
        case .interrupted:
            return "网络连接已断开，请稍后重试"
        case .http(let status, let oauth):
            if let oauth {
                return oauth.userMessage
            }
            switch status {
            case 401:
                return "登录已过期，请重新登录"
            case 403:
                return "当前账号没有权限执行此操作"
            case 404:
                return "未找到对应内容"
            case 429:
                return "操作过于频繁，请稍后再试"
            case 500...599:
                return "服务器暂时出现异常，请稍后再试（HTTP \(status)）"
            case 400...499:
                return "请求无法处理，请稍后再试"
            default:
                return "请求未能完成，请稍后重试"
            }
        case .storage:
            return "本地数据读写失败，请检查设备可用空间后重试"
        case .badResponse:
            return "服务器返回了无法识别的数据格式"
        case .notLoggedIn:
            return "请先登录 bgm.tv 账号后再操作"
        case .sessionChanged:
            return "账号已切换，当前操作已取消"
        case .rejected(let reason):
            return reason.userMessage
        case .unknown:
            return "发生未知错误，请稍后重试"
        }
    }
}

private extension OAuthError {
    var userMessage: String {
        switch self {
        case .invalidGrant:
            "登录凭据已失效，请重新登录"
        case .invalidClient, .invalidRequest, .unauthorized:
            "授权验证失败，请重新登录"
        case .accessDenied:
            "已取消授权登录"
        }
    }
}

private extension RejectReason {
    var userMessage: String {
        switch self {
        case .webLoginRequired:
            "此操作需要 bgm.tv 网页会话"
        case .tokenScopeMissing:
            "登录授权缺少权限，请在设置里退出后重新登录"
        case .loginCallbackMismatch:
            "授权回调与本次登录不匹配，请重新发起登录"
        case .verificationFailed:
            "人机验证未通过，请重新验证后再试"
        case .groupMembersOnly:
            "非公开小组仅成员可发言或回复"
        case .postingNotAllowed:
            "当前账号被禁言或话题已关闭，无法发表内容"
        case .editNotAllowed:
            "楼下已有回复或话题已关闭，无法修改该楼层"
        case .webFallbackUnavailable:
            "服务端暂不可用，请前往网页端完成此操作"
        case .loginCaptchaWrong:
            "验证码输入有误，请重新输入"
        case .loginCredentialsWrong:
            "邮箱或密码不正确，请检查后重试"
        case .loginTooManyAttempts:
            "登录失败次数过多，请稍后再试"
        case .loginFailed:
            "登录未成功，请检查输入信息后重试"
        case .subjectUncollectUnavailable:
            "暂时无法移除收藏，请前往网页端操作"
        case .nsfwSettingNotAllowed:
            "当前账号不能修改 NSFW 设置"
        case .privacySettingUnavailable:
            "暂时无法保存该设置，请前往网页端修改"
        case .unfriendUnavailable:
            "暂时无法取消关注，请前往网页端操作"
        case .blockUnavailable:
            "暂时无法更新绝交状态，请前往网页端操作"
        case .timelineDeleteUnavailable:
            "暂时无法删除该动态，请前往网页端删除"
        case .replyUnavailable:
            "暂时无法提交回复，请前往网页端回复"
        case .groupMembershipUnavailable:
            "暂时无法更改小组成员状态，请前往网页端操作"
        case .monoUncollectUnavailable:
            "暂时无法取消收藏，请前往网页端操作"
        case .indexUncollectUnavailable:
            "暂时无法取消收藏该目录，请前往网页端的目录页取消"
        case .pmReceiverNotFound:
            "未找到该收件人，请确认对方账号后再发"
        case .pmNotSent:
            "短信未能发出，请稍后重试或前往网页端发送"
        case .pmDeleteUnavailable:
            "暂时无法删除该短信，请前往网页端操作"
        case .indexEditQuotaExceeded:
            "本次调整超出目录编辑频率上限（每 5 分钟最多 15 次），请稍后再试"
        case .updatePackageMismatch:
            "下载的安装包校验摘要与发布信息不一致，已自动清理损坏文件"
        case .updateSourceUnavailable:
            "此版本未配置应用更新源"
        }
    }
}
