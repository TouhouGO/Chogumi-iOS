import ChogumiModel
import Foundation

/// 服务端返回非 2xx 响应时携带状态码与原始响应体，交由 `FailureMapper` 统一映射。
public struct HTTPStatusError: Error, Sendable, Equatable {
    public let statusCode: Int
    public let body: Data

    public init(statusCode: Int, body: Data = Data()) {
        self.statusCode = statusCode
        self.body = body
    }
}

/// 异常 → `Failure` 映射的唯一判定处。
/// 服务端错误原文不直接上屏，仅提取可识别的 OAuth / p1 错误码。
public enum FailureMapper {
    public static func toFailure(_ error: any Error) throws -> Failure {
        if error is CancellationError {
            throw error
        }
        if let urlError = error as? URLError, urlError.code == .cancelled, Task.isCancelled {
            throw CancellationError()
        }
        if let failure = error as? Failure {
            return failure
        }
        if error is CollectionNotCollectedError {
            return .http(status: 404)
        }
        if let httpError = error as? HTTPStatusError {
            let detail = try? bangumiJSONDecoder().decode(ErrorDetailDTO.self, from: httpError.body)
            if let rejected = rejection(
                status: httpError.statusCode,
                code: detail?.code,
                description: detail?.description,
                message: detail?.message
            ) {
                return rejected
            }
            return .http(
                status: httpError.statusCode,
                oauth: OAuthError.of(detail?.code) ?? OAuthError.of(detail?.error)
            )
        }
        if error is DecodingError {
            return .badResponse
        }
        if let urlError = error as? URLError {
            return networkFailure(for: urlError)
        }
        return .unknown
    }

    public static func networkFailure(for urlError: URLError) -> Failure {
        switch urlError.code {
        case .timedOut:
            return .timeout
        case .notConnectedToInternet,
             .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .internationalRoamingOff,
             .dataNotAllowed,
             .callIsActive:
            return .offline
        default:
            return .interrupted
        }
    }

    /// 仅在超时或传输途中断开时允许只读重试；断网与取消不重试。
    public static func isRetryableNetworkError(_ error: any Error) -> Bool {
        if Task.isCancelled || error is CancellationError {
            return false
        }
        guard let urlError = error as? URLError else {
            return false
        }
        if urlError.code == .cancelled && Task.isCancelled {
            return false
        }
        return networkFailure(for: urlError).mayHaveReachedServer
    }

    private static func rejection(
        status: Int,
        code: String?,
        description: String?,
        message: String?
    ) -> Failure? {
        if code == "CAPTCHA_ERROR" {
            return .rejected(.verificationFailed)
        }
        if code == "NOT_JOIN_PRIVATE_GROUP_ERROR" {
            return .rejected(.groupMembersOnly)
        }
        if status == 403 && isTokenScopeMissing(code: code, description: description, message: message) {
            return .rejected(.tokenScopeMissing)
        }
        if status == 403,
           code == "NOT_ALLOWED",
           message == "you don't have permission to set nsfw subject preference" {
            return .rejected(.nsfwSettingNotAllowed)
        }
        return nil
    }

    private static func isTokenScopeMissing(
        code: String?,
        description: String?,
        message: String?
    ) -> Bool {
        if description == "insufficient token scope" {
            return true
        }
        guard code == "NOT_ALLOWED", let message else {
            return false
        }
        return message.wholeMatch(of: /^you don't have permission to (?:read|write):[a-z_]+$/) != nil
    }
}
