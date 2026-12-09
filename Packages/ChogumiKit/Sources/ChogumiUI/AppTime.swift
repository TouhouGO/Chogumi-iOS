import ChogumiModel
import Foundation
import Observation
import SwiftUI

/// 全应用唯一的前台时间刻度：由可注入 `AppClock` 驱动，整分钟边界对齐跳动，
/// 统一派生北京时间（UTC+8）业务日与放送日口径（UTC+4，04:00 切日）。
@Observable
@MainActor
public final class AppTime {
    public static let minuteMillis: Int64 = 60_000

    private let clock: any AppClock
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    /// 当前墙钟毫秒时间戳。
    public private(set) var nowMillis: Int64

    /// 当前业务日（北京时间 UTC+8）。
    public var today: BangumiSite.CalendarDay {
        BangumiSite.businessDate(atMillis: nowMillis)
    }

    /// 当前放送日口径下的星期与时刻（UTC+4，北京时间 04:00 切日）。
    public var airingNow: AiringNow {
        ChogumiModel.airingNow(atMillis: nowMillis)
    }

    /// 当前放送日口径下的自然日（UTC+4，深夜番归属前一天）。
    public var airingDate: BangumiSite.CalendarDay {
        ChogumiModel.airingDate(atMillis: nowMillis)
    }

    /// 前台整分钟跳动是否处于运行状态。
    public var isTicking: Bool {
        tickTask != nil
    }

    public init(clock: any AppClock = SystemClock()) {
        self.clock = clock
        self.nowMillis = clock.nowMillis()
    }

    isolated deinit {
        tickTask?.cancel()
    }

    /// 立即读取时钟并同步 `nowMillis`、`today` 与 `airingNow`。
    public func refreshNow() {
        nowMillis = clock.nowMillis()
    }

    /// 启动前台整分钟对齐计时：先立即校时一次，之后每次在整分钟边界唤醒刷新。
    public func startForegroundTicks() {
        stopForegroundTicks()
        refreshNow()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let waitMillis = self.map({ Self.millisUntilNextMinute(from: $0.nowMillis) }) else {
                    return
                }
                do {
                    try await Task.sleep(for: .milliseconds(waitMillis))
                } catch {
                    return
                }
                guard !Task.isCancelled, self != nil else { return }
                self?.refreshNow()
            }
        }
    }

    /// 停止前台计时（切入后台或视图释放时调用）。
    public func stopForegroundTicks() {
        tickTask?.cancel()
        tickTask = nil
    }

    /// 计算 `nowMillis` 距离下一个整分钟边界的等待毫秒数（范围 `1...60_000`）。
    public static func millisUntilNextMinute(from nowMillis: Int64) -> Int64 {
        let remainder = ((nowMillis % minuteMillis) + minuteMillis) % minuteMillis
        return minuteMillis - remainder
    }
}

private struct ChogumiAppTimeKey: EnvironmentKey {
    static let defaultValue: AppTime? = nil
}

public extension EnvironmentValues {
    /// 全应用共享的前台时间刻度；由应用壳层统一注入。
    var chogumiAppTime: AppTime? {
        get { self[ChogumiAppTimeKey.self] }
        set { self[ChogumiAppTimeKey.self] = newValue }
    }
}
