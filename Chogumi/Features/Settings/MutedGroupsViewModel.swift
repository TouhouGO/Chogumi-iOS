import ChogumiData
import ChogumiModel
import Foundation
import Observation

/// 「屏蔽的小组」二级页状态机：实时观察当前账号的本机屏蔽小组名单，支持按会话安全取消屏蔽。
@Observable
@MainActor
final class MutedGroupsViewModel {
    let container: AppContainer

    private(set) var groupsLoad: Load<[GroupSummaryBo]> = .pending
    private(set) var pendingUnmuteNames: Set<String> = []

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var observerGeneration: UInt64 = 0
    @ObservationIgnored private var activeSession: AccountSession?
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private var sessionObserverTask: Task<Void, Never>?
    @ObservationIgnored private var observeTask: Task<Void, Never>?
    @ObservationIgnored private var unmuteTasks: [String: Task<Void, Never>] = [:]

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        sessionObserverTask?.cancel()
        cancelAllTasks()
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        startSessionObserver()
    }

    /// 若此前因存储故障退出会话观察，在容器会话状态恢复时自动重新挂接观察流。
    func ensureSessionObserver() {
        guard hasStarted, activeSession == nil, sessionObserverTask == nil else { return }
        startSessionObserver()
    }

    func retry() {
        if activeSession == nil {
            startSessionObserver()
            return
        }
        restartObservation()
    }

    func unmute(_ group: GroupSummaryBo) {
        let name = group.name
        guard let session = activeSession, !pendingUnmuteNames.contains(name) else { return }
        pendingUnmuteNames.insert(name)
        let generation = sessionGeneration
        let repository = container.groupMuteRepository

        unmuteTasks[name]?.cancel()
        unmuteTasks[name] = Task { [weak self] in
            defer {
                if let self, self.sessionGeneration == generation {
                    self.pendingUnmuteNames.remove(name)
                    self.unmuteTasks.removeValue(forKey: name)
                }
            }
            do {
                let outcome = try await repository.unmute(name: name, expectedSession: session)
                guard let self, !Task.isCancelled, self.sessionGeneration == generation else { return }
                if case .failed(let failure) = outcome, failure != .sessionChanged {
                    self.container.failureNotices.post(failure: failure) { [weak self] in
                        self?.unmute(group)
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
        if activeSession == nil {
            groupsLoad = .pending
        }
        let tokenStore = container.tokenStore
        sessionObserverTask = Task { [weak self] in
            guard let stream = try? await tokenStore.sessions() else {
                guard let self, !Task.isCancelled, generation == self.observerGeneration else { return }
                self.sessionObserverTask = nil
                self.groupsLoad = .failed(.storage)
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
        guard session != activeSession else { return }
        activeSession = session
        sessionGeneration &+= 1
        cancelAllTasks()
        pendingUnmuteNames.removeAll()
        groupsLoad = .pending
        restartObservation()
    }

    private func restartObservation() {
        observeTask?.cancel()
        let generation = sessionGeneration
        let repository = container.groupMuteRepository
        if groupsLoad.valueOrNil == nil {
            groupsLoad = .pending
        }
        observeTask = Task { [weak self] in
            let stream = repository.observeAll()
            for await next in stream {
                guard let self, !Task.isCancelled, self.sessionGeneration == generation else { break }
                if case .failed(let failure) = next,
                   let hidden = self.groupsLoad.hiddenFailure(of: .failed(failure)) {
                    self.container.failureNotices.post(failure: hidden) { [weak self] in
                        self?.retry()
                    }
                }
                self.groupsLoad = self.groupsLoad.advance(to: next)
            }
        }
    }

    private func cancelAllTasks() {
        observeTask?.cancel()
        observeTask = nil
        for task in unmuteTasks.values {
            task.cancel()
        }
        unmuteTasks.removeAll()
    }
}
