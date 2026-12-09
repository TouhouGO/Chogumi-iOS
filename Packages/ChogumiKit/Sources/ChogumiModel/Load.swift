import Foundation

/// 「先缓存、后网络」加载流中的一拍状态。
public enum Load<Value: Sendable>: Sendable {
    case pending
    case ready(Value, fromCache: Bool = false)
    case failed(Failure)

    public var valueOrNil: Value? {
        if case .ready(let value, _) = self { return value }
        return nil
    }

    public var failureOrNil: Failure? {
        if case .failed(let failure) = self { return failure }
        return nil
    }

    /// 推进页面状态：已有可显示内容时不让「等待」或「失败」抹掉屏上已有内容。
    public func advance(to next: Load<Value>) -> Load<Value> {
        if case .ready = self, !next.isReady {
            return self
        }
        return next
    }

    /// 若 `next` 是失败且会被当前 `.ready` 内容遮盖，返回该失败以便界面额外提示。
    public func hiddenFailure(of next: Load<Value>) -> Failure? {
        if case .ready = self, case .failed(let failure) = next {
            return failure
        }
        return nil
    }

    public func map<NewValue: Sendable>(_ transform: (Value) -> NewValue) -> Load<NewValue> {
        switch self {
        case .pending: .pending
        case .ready(let value, let fromCache): .ready(transform(value), fromCache: fromCache)
        case .failed(let failure): .failed(failure)
        }
    }

    private var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

extension Load: Equatable where Value: Equatable {}

public extension Outcome {
    func toLoad() -> Load<Value> {
        switch self {
        case .success(let value): .ready(value)
        case .failed(let failure): .failed(failure)
        }
    }
}
