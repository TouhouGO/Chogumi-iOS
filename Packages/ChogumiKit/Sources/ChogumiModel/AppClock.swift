import Foundation

/// 墙钟（毫秒）：业务与缓存新鲜度判定统一从它取当前时刻，测试可注入确定性时钟。
public protocol AppClock: Sendable {
    func nowMillis() -> Int64
}

public struct SystemClock: AppClock {
    public init() {}

    public func nowMillis() -> Int64 {
        Int64((Date.now.timeIntervalSince1970 * 1000.0).rounded(.towardZero))
    }
}
