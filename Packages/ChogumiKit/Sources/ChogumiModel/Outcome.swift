import Foundation

/// 一次性操作（单次请求或写入）的结果：成功或失败。
public enum Outcome<Value: Sendable>: Sendable {
    case success(Value)
    case failed(Failure)

    public var valueOrNil: Value? {
        if case .success(let value) = self { return value }
        return nil
    }

    public var failureOrNil: Failure? {
        if case .failed(let failure) = self { return failure }
        return nil
    }

    public func map<NewValue: Sendable>(_ transform: (Value) -> NewValue) -> Outcome<NewValue> {
        switch self {
        case .success(let value): .success(transform(value))
        case .failed(let failure): .failed(failure)
        }
    }

    /// 发言/编辑类写接口返回 HTTP 403 时收敛成明确拒绝原因；其余结果原样透传。
    public func forbiddenAs(_ reason: RejectReason) -> Outcome<Value> {
        if case .failed(.http(status: 403, _)) = self {
            return .failed(.rejected(reason))
        }
        return self
    }
}

extension Outcome: Equatable where Value: Equatable {}
