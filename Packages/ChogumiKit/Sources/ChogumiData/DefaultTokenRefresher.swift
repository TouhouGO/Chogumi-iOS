import ChogumiModel
import ChogumiNetwork
import Foundation

/// 401 访问令牌单飞刷新器。
///
/// - 串行排队：并发 401 唤醒后发现当前令牌已被前一轮刷新或已换号，则直接跳过网络刷新；
/// - 只有 OAuth 端点以 400 / 401 且错误明确为 `invalid_grant` 拒绝刷新令牌时才清空会话；
/// - 其余 4xx 保留凭据并抛回刷新端点失败（若途中已换号则转为 `SessionChangedError`）；断网、超时与 5xx 保留登录并返回 `false`。
public actor DefaultTokenRefresher: TokenRefresher {
    private enum SingleRefreshResult: Sendable {
        case refreshed(Bool)
        case clientFailure(session: AccountSession, failure: Failure)
        case sessionChanged
    }

    private let authAPI: AuthAPI
    private let tokenStore: TokenStore
    private var activeRefresh: (id: UUID, rejectedToken: String, task: Task<SingleRefreshResult, Never>)?

    public init(authAPI: AuthAPI, tokenStore: TokenStore) {
        self.authAPI = authAPI
        self.tokenStore = tokenStore
    }

    public func refresh(rejectedAccessToken: String?) async throws -> Bool {
        guard let rejectedAccessToken else {
            return false
        }

        while let current = activeRefresh {
            let sharedOutcome = await current.task.value
            // 针对同一被拒令牌的并发 401 直接复用本轮单飞结果（无论成功还是失败），防止故障时惊群重发。
            if current.rejectedToken == rejectedAccessToken {
                return try await resolve(sharedOutcome)
            }
        }

        let refreshID = UUID()
        let task = Task<SingleRefreshResult, Never> {
            let outcome = await self.performSingleRefresh(rejectedAccessToken: rejectedAccessToken)
            // 先清掉 activeRefresh 再让 Task 返回，避免等待方醒来后再次看到同一个已完成任务。
            self.clearActiveRefresh(id: refreshID)
            return outcome
        }
        activeRefresh = (refreshID, rejectedAccessToken, task)
        let outcome = await task.value
        return try await resolve(outcome)
    }

    private func resolve(_ result: SingleRefreshResult) async throws -> Bool {
        switch result {
        case .refreshed(let ok):
            return ok
        case .sessionChanged:
            throw SessionChangedError()
        case .clientFailure(let session, let failure):
            try await tokenStore.requireCurrent(session)
            throw failure
        }
    }

    private func clearActiveRefresh(id: UUID) {
        if activeRefresh?.id == id {
            activeRefresh = nil
        }
    }

    private func performSingleRefresh(rejectedAccessToken: String) async -> SingleRefreshResult {
        let tokenStore = self.tokenStore
        let authAPI = self.authAPI

        guard let grantOutcome = try? await outcomeOf({ try await tokenStore.refreshGrant() }),
              case .success(let grantOptional) = grantOutcome,
              let grant = grantOptional else {
            return .refreshed(false)
        }

        if grant.accessToken != rejectedAccessToken {
            return .refreshed(grant.accessToken != nil)
        }

        do {
            let outcome = try await outcomeOf {
                try await authAPI.refresh(refreshToken: grant.refreshToken)
            }
            switch outcome {
            case .success(let response):
                let updated = (try? await tokenStore.refreshSession(
                    grant.session,
                    accessToken: response.accessToken,
                    refreshToken: response.refreshToken
                )) ?? false
                return .refreshed(updated)
            case .failed(let failure):
                if failure.rejectsRefreshToken {
                    try? await tokenStore.clear(expected: grant.session)
                    return .refreshed(false)
                }
                if case .http(let status, _) = failure, (400...499).contains(status) {
                    do {
                        try await tokenStore.requireCurrent(grant.session)
                    } catch is SessionChangedError {
                        return .sessionChanged
                    } catch {
                        return .refreshed(false)
                    }
                    return .clientFailure(session: grant.session, failure: failure)
                }
                return .refreshed(false)
            }
        } catch {
            return .refreshed(false)
        }
    }
}

private extension Failure {
    var rejectsRefreshToken: Bool {
        if case .http(let status, let oauth) = self {
            return (status == 400 || status == 401) && oauth == .invalidGrant
        }
        return false
    }
}
