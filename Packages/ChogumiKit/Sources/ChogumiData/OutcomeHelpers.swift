import ChogumiModel
import ChogumiNetwork
import Foundation

/// 执行过程中账号发生变化（登出或换号），结果不得写回当前账号。
public struct SessionChangedError: Error, Sendable {
    public init() {}
}

/// 将任意非取消异常映射为 `Failure` 的数据层统一入口。
public func classifyFailure(_ error: any Error) throws(CancellationError) -> Failure {
    if let cancel = error as? CancellationError {
        throw cancel
    }
    if error is SessionChangedError {
        return .sessionChanged
    }
    do {
        return try FailureMapper.toFailure(error)
    } catch let cancel as CancellationError {
        throw cancel
    } catch {
        return .unknown
    }
}

/// 本机存储读写异常的统一映射。
public func classifyStorageFailure(_ error: any Error) throws(CancellationError) -> Failure {
    if let cancel = error as? CancellationError {
        throw cancel
    }
    if error is SessionChangedError {
        return .sessionChanged
    }
    if let failure = error as? Failure {
        return failure
    }
    return .storage
}

/// 执行一次网络或混合异步操作，收口为 `Outcome`；任务取消原样向上传播。
public func outcomeOf<Value: Sendable>(
    isolation: isolated (any Actor)? = #isolation,
    _ operation: () async throws -> Value
) async throws(CancellationError) -> Outcome<Value> {
    do {
        return .success(try await operation())
    } catch {
        return .failed(try classifyFailure(error))
    }
}

/// 执行一次纯本机存储操作，收口为 `Outcome`；任务取消原样向上传播。
public func storageOutcomeOf<Value: Sendable>(
    isolation: isolated (any Actor)? = #isolation,
    _ operation: () async throws -> Value
) async throws(CancellationError) -> Outcome<Value> {
    do {
        return .success(try await operation())
    } catch {
        return .failed(try classifyStorageFailure(error))
    }
}

public extension Outcome {
    /// 当写接口遇到服务端 5xx 时，改走网页会话执行 `onWeb` 并回读确认。
    /// 超时不在此列：若网页侧是不可幂等的单次链接点击，盲目重试会把已成功的操作报成失败。
    func onWebIfServerError(
        reason: RejectReason = .webFallbackUnavailable,
        onWeb: () async throws -> Value
    ) async throws(CancellationError) -> Outcome<Value> {
        try await onWebWhen(reason: reason, onWeb: onWeb) { $0.isServerError }
    }

    /// 当写接口返回 5xx 或超时（`Failure.timeout`）且网页侧操作本身幂等（例如整张设置表单覆盖提交）时，
    /// 改走网页会话补偿并回读终态确认。
    func onWebIfUnconfirmed(
        reason: RejectReason = .webFallbackUnavailable,
        onWeb: () async throws -> Value
    ) async throws(CancellationError) -> Outcome<Value> {
        try await onWebWhen(reason: reason, onWeb: onWeb) { $0.isServerError || $0 == .timeout }
    }

    /// 发言类或编辑类写接口被 403 拒绝时替换为明确业务原因，其余失败保持原样。
    func forbiddenAs(_ reason: RejectReason) -> Outcome<Value> {
        if case .failed(.http(let status, _)) = self, status == 403 {
            return .failed(.rejected(reason))
        }
        return self
    }

    private func onWebWhen(
        reason: RejectReason,
        onWeb: () async throws -> Value,
        shouldFallback: (Failure) -> Bool
    ) async throws(CancellationError) -> Outcome<Value> {
        guard case .failed(let failure) = self, shouldFallback(failure) else {
            return self
        }
        let webResult = try await outcomeOf { try await onWeb() }
        switch webResult {
        case .success:
            return webResult
        case .failed(let webFailure):
            if webFailure.keptFromWeb {
                return webResult
            }
            return .failed(.rejected(reason))
        }
    }
}

private extension Failure {
    var keptFromWeb: Bool {
        switch self {
        case .rejected(.webLoginRequired),
             .rejected(.tokenScopeMissing),
             .notLoggedIn,
             .sessionChanged,
             .offline,
             .timeout,
             .interrupted:
            true
        default:
            false
        }
    }
}
