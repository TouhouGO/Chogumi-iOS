import ChogumiData
import ChogumiModel
import Foundation
import Observation

/// 「内容过滤」二级页状态机：完整对齐安卓 `ContentSettingsViewModel` 四态 NSFW 开关逻辑。
///
/// - 跟随 `TokenStore.sessions()` 感知账号会话代数（含登出与同号重登），切号立即作废在途读写；
/// - 读盘先落缓存值再向 `/p1/privacy` 刷新，失败时已有值保留并经全局通道提示、无值落入不可用失败态附内联重试；
/// - 拨动开关期间标记 `isPending = true` 禁止并发连点，失败回读本地缓存恢复服务端真实值（含 403 明确拒绝修改时的锁定）。
@Observable
@MainActor
final class ContentSettingsViewModel {
    let container: AppContainer

    private(set) var nsfwState: NsfwSwitchState = .loggedOut

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var observerGeneration: UInt64 = 0
    @ObservationIgnored private var nsfwSession: AccountSession?
    @ObservationIgnored private var nsfwRound: UInt64 = 0
    @ObservationIgnored private var sessionObserverTask: Task<Void, Never>?
    @ObservationIgnored private var nsfwLoadTask: Task<Void, Never>?
    @ObservationIgnored private var nsfwWriteTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        sessionObserverTask?.cancel()
        nsfwLoadTask?.cancel()
        nsfwWriteTask?.cancel()
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        startSessionObserver()
    }

    /// 若此前因存储故障退出会话观察，在容器会话状态恢复时自动重新挂接观察流。
    func ensureSessionObserver() {
        guard hasStarted, nsfwSession == nil, sessionObserverTask == nil else { return }
        startSessionObserver()
    }

    func retryNsfw() {
        guard !nsfwState.isPending else { return }
        if nsfwSession == nil {
            startSessionObserver()
            return
        }
        loadNsfw()
    }

    func setShowNsfw(_ value: Bool) {
        guard let session = nsfwSession,
              case .editable(let currentPreference, let isPending) = nsfwState,
              !isPending else { return }
        nsfwRound &+= 1
        let round = nsfwRound
        nsfwLoadTask?.cancel()
        nsfwLoadTask = nil
        nsfwWriteTask?.cancel()
        let optimisticPreference = NsfwPreference(
            allowNsfw: value,
            showNsfwSubject: value,
            canSetNsfwSubject: currentPreference.canSetNsfwSubject
        )
        nsfwState = .editable(optimisticPreference, isPending: true)

        let repository = container.nsfwPreferenceRepository
        nsfwWriteTask = Task { [weak self] in
            do {
                let outcome = try await repository.setShowNsfw(value, session: session)
                guard let self, !Task.isCancelled, self.ownsNsfw(session: session, round: round) else { return }
                switch outcome {
                case .success(let updated):
                    self.settleNsfw(session: session, round: round, next: .from(updated))
                case .failed(let failure):
                    guard failure != .sessionChanged else { return }
                    let restoredOutcome = try await outcomeOf {
                        try await repository.cached(session: session)
                    }
                    guard !Task.isCancelled, self.ownsNsfw(session: session, round: round) else { return }
                    if case .failed(.sessionChanged) = restoredOutcome {
                        return
                    }
                    let nextState: NsfwSwitchState
                    let noticeFailure: Failure
                    switch restoredOutcome {
                    case .success(let cached):
                        nextState = cached.map(NsfwSwitchState.from) ?? .editable(currentPreference, isPending: false)
                        noticeFailure = failure
                    case .failed(let restoreFailure):
                        nextState = .editable(currentPreference, isPending: false)
                        noticeFailure = restoreFailure
                    }
                    self.settleNsfw(session: session, round: round, next: nextState)
                    self.container.failureNotices.post(failure: noticeFailure) { [weak self] in
                        self?.retryNsfw()
                    }
                }
            } catch {
                // 任务取消静默退出。
            }
        }
    }

    // MARK: - Private

    private func startSessionObserver() {
        observerGeneration &+= 1
        let generation = observerGeneration
        sessionObserverTask?.cancel()
        if nsfwSession == nil {
            nsfwState = .unavailable(isLoading: true)
        }
        let tokenStore = container.tokenStore
        sessionObserverTask = Task { [weak self] in
            guard let stream = try? await tokenStore.sessions() else {
                guard let self, !Task.isCancelled, generation == self.observerGeneration else { return }
                self.sessionObserverTask = nil
                self.nsfwState = .unavailable(isLoading: false, failure: .storage)
                return
            }
            for await session in stream {
                guard let self, !Task.isCancelled, generation == self.observerGeneration else { break }
                self.applySession(session)
            }
            if let self, generation == self.observerGeneration {
                self.sessionObserverTask = nil
            }
        }
    }

    private func applySession(_ session: AccountSession) {
        guard session != nsfwSession else { return }
        nsfwSession = session
        nsfwRound &+= 1
        nsfwLoadTask?.cancel()
        nsfwLoadTask = nil
        nsfwWriteTask?.cancel()
        nsfwWriteTask = nil
        if session.isAuthenticated {
            nsfwState = .unavailable(isLoading: true)
            loadNsfw()
        } else {
            nsfwState = .loggedOut
        }
    }

    private func loadNsfw() {
        guard let session = nsfwSession, session.isAuthenticated else { return }
        nsfwRound &+= 1
        let round = nsfwRound
        nsfwLoadTask?.cancel()
        if case .unavailable = nsfwState {
            nsfwState = .unavailable(isLoading: true)
        }

        let repository = container.nsfwPreferenceRepository
        nsfwLoadTask = Task { [weak self] in
            do {
                let cachedOutcome = try await outcomeOf {
                    try await repository.cached(session: session)
                }
                guard let self, !Task.isCancelled, self.ownsNsfw(session: session, round: round) else { return }
                switch cachedOutcome {
                case .success(let cached):
                    if let cached {
                        self.settleNsfw(session: session, round: round, next: .from(cached))
                    }
                case .failed(let failure):
                    self.failNsfw(session: session, round: round, failure: failure)
                    return
                }

                let refreshed = try await repository.refresh(session: session)
                guard !Task.isCancelled, self.ownsNsfw(session: session, round: round) else { return }
                switch refreshed {
                case .success(let updated):
                    self.settleNsfw(session: session, round: round, next: .from(updated))
                case .failed(let failure):
                    self.failNsfw(session: session, round: round, failure: failure)
                }
            } catch {
                // 任务取消静默退出。
            }
        }
    }

    private func ownsNsfw(session: AccountSession, round: UInt64) -> Bool {
        nsfwSession == session && nsfwRound == round
    }

    private func settleNsfw(session: AccountSession, round: UInt64, next: NsfwSwitchState) {
        guard ownsNsfw(session: session, round: round) else { return }
        nsfwState = next
    }

    private func failNsfw(session: AccountSession, round: UInt64, failure: Failure) {
        guard ownsNsfw(session: session, round: round), failure != .sessionChanged else { return }
        switch nsfwState {
        case .editable, .locked:
            container.failureNotices.post(failure: failure) { [weak self] in
                self?.retryNsfw()
            }
        case .loggedOut, .unavailable:
            nsfwState = .unavailable(isLoading: false, failure: failure)
        }
    }
}
