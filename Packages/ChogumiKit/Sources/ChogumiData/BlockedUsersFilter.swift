import ChogumiModel
import Foundation

/// 分页列表的绝交名单过滤器（`@MainActor`，与 `Pager` 同一执行域）：
///
/// - 订阅 `BlockedUsersFeed.current()`，名单变化（绝交 / 取消绝交 / 换号）时回调 `onChange` 令 `Pager.represent()` 重算可见条目；
/// - 首屏取页经 `alongside` 与等待首份名单并行，首份名单到达后才交出页面，避免绝交内容闪现；
/// - `fetch` 抛出错误时，等待名单的任务随结构化并发立即取消并原样抛出 `fetch` 错误。
@MainActor
public final class BlockedUsersFilter {
    private var currentBlocked: BlockedUsers?
    private var firstWaiters: [UUID: CheckedContinuation<BlockedUsers, Never>] = [:]
    private var observeTask: Task<Void, Never>?

    public init(
        feed: any BlockedUsersFeed,
        onChange: @escaping @MainActor () -> Void
    ) {
        self.observeTask = Task { @MainActor [weak self] in
            for await next in feed.current() {
                guard let self, !Task.isCancelled else { break }
                self.currentBlocked = next
                self.resumeFirstWaiters(with: next)
                onChange()
            }
            guard let self, !Task.isCancelled else { return }
            if self.currentBlocked == nil {
                self.currentBlocked = BlockedUsers.none
                self.resumeFirstWaiters(with: BlockedUsers.none)
            }
        }
    }

    isolated deinit {
        observeTask?.cancel()
        resumeFirstWaiters(with: .none)
    }

    /// 并行执行取页请求与等待首份绝交名单；`fetch` 失败时取消名单等待并原样抛出错误。
    public func alongside<R: Sendable>(
        _ fetch: @escaping @Sendable () async throws -> R
    ) async throws -> R {
        async let fetched = fetch()
        async let known = waitForFirst()
        let value = try await fetched
        _ = await known
        return value
    }

    /// 按当前名单过滤条目（`authorOf` 返回 `nil` 时保留）；须在经 `alongside` 取页之后调用。
    public func visible<T>(_ items: [T], authorOf: (T) -> Int?) -> [T] {
        guard let currentBlocked else {
            preconditionFailure("绝交名单尚未到达：请先经 alongside 取页")
        }
        return items.filter { !currentBlocked.hides(authorOf($0)) }
    }

    private func waitForFirst() async -> BlockedUsers {
        if let currentBlocked {
            return currentBlocked
        }
        if Task.isCancelled {
            return .none
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if let currentBlocked = self.currentBlocked {
                    continuation.resume(returning: currentBlocked)
                    return
                }
                if Task.isCancelled {
                    continuation.resume(returning: .none)
                    return
                }
                self.firstWaiters[id] = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if let waiter = self?.firstWaiters.removeValue(forKey: id) {
                    waiter.resume(returning: .none)
                }
            }
        }
    }

    private func resumeFirstWaiters(with blocked: BlockedUsers) {
        guard !firstWaiters.isEmpty else { return }
        let waiters = firstWaiters.values
        firstWaiters.removeAll()
        for waiter in waiters {
            waiter.resume(returning: blocked)
        }
    }
}
