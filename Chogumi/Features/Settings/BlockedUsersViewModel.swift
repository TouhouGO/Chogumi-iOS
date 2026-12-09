import ChogumiData
import ChogumiModel
import Foundation
import Observation

/// 「绝交名单」二级页状态机：对齐安卓 `BlockedUsersViewModel`，读取服务端绝交名单并按会话安全逐个取消绝交。
@Observable
@MainActor
final class BlockedUsersViewModel {
    let container: AppContainer

    private(set) var usersLoad: Load<[UserBo]> = .pending
    private(set) var pendingUnblockKeys: Set<String> = []
    var pendingConfirmUnblock: UserBo?

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var observerGeneration: UInt64 = 0
    @ObservationIgnored private var activeSession: AccountSession?
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var sessionObserverTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var unblockTasks: [String: Task<Void, Never>] = [:]

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        sessionObserverTask?.cancel()
        cancelAllTasks()
    }

    static func userKey(for user: UserBo) -> String {
        userKeyOf(username: user.username, uid: user.id)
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
        load(surfaceFailure: false)
    }

    func refresh() async {
        if activeSession == nil {
            startSessionObserver()
            return
        }
        load(surfaceFailure: true)
        if let task = loadTask {
            await task.value
        }
    }

    func confirmPendingUnblock() {
        guard let user = pendingConfirmUnblock else { return }
        pendingConfirmUnblock = nil
        unblock(user)
    }

    func unblock(_ user: UserBo) {
        let key = Self.userKey(for: user)
        guard let session = activeSession,
              session.isAuthenticated,
              !key.isEmpty,
              !pendingUnblockKeys.contains(key) else { return }
        pendingUnblockKeys.insert(key)
        let generation = sessionGeneration
        let userRepo = container.userRepository

        unblockTasks[key]?.cancel()
        unblockTasks[key] = Task { [weak self] in
            defer {
                if let self, self.sessionGeneration == generation {
                    self.pendingUnblockKeys.remove(key)
                    self.unblockTasks.removeValue(forKey: key)
                }
            }
            do {
                let outcome = try await userRepo.removeUserFromBlocklist(
                    username: key,
                    expectedSession: session
                )
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == generation,
                      self.activeSession == session else { return }
                switch outcome {
                case .success:
                    // 取消并作废写成功前发起的在途列表刷新，防止旧快照解析完资料后把已移出用户覆写回来。
                    self.invalidateInFlightLoad()
                    self.usersLoad = self.usersLoad.map { list in
                        list.filter { Self.userKey(for: $0) != key }
                    }
                case .failed(let failure):
                    if failure == .notLoggedIn {
                        self.container.requestLogin()
                    } else if failure != .sessionChanged {
                        self.container.failureNotices.post(failure: failure) { [weak self] in
                            self?.unblock(user)
                        }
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
            usersLoad = .pending
        }
        let tokenStore = container.tokenStore
        sessionObserverTask = Task { [weak self] in
            guard let stream = try? await tokenStore.sessions() else {
                guard let self, !Task.isCancelled, generation == self.observerGeneration else { return }
                self.sessionObserverTask = nil
                self.usersLoad = .failed(.storage)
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

    private func invalidateInFlightLoad() {
        loadGeneration &+= 1
        loadTask?.cancel()
        loadTask = nil
    }

    private func applySession(_ session: AccountSession) {
        guard session != activeSession else { return }
        activeSession = session
        sessionGeneration &+= 1
        loadGeneration &+= 1
        cancelAllTasks()
        pendingUnblockKeys.removeAll()
        pendingConfirmUnblock = nil
        if session.isAuthenticated {
            usersLoad = .pending
            load(surfaceFailure: false)
        } else {
            usersLoad = .failed(.notLoggedIn)
        }
    }

    private func load(surfaceFailure: Bool) {
        guard let session = activeSession else { return }
        guard session.isAuthenticated else {
            usersLoad = .failed(.notLoggedIn)
            return
        }
        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        let sessionGen = sessionGeneration
        if usersLoad.valueOrNil == nil {
            usersLoad = .pending
        }

        let repository = container.blocklistRepository
        loadTask = Task { [weak self] in
            do {
                let outcome = try await repository.blockedUsers(expectedSession: session)
                guard let self,
                      !Task.isCancelled,
                      self.sessionGeneration == sessionGen,
                      self.loadGeneration == generation,
                      self.activeSession == session else { return }
                switch outcome {
                case .success(let users):
                    self.usersLoad = .ready(users, fromCache: false)
                case .failed(let failure):
                    guard failure != .sessionChanged else { return }
                    let failed: Load<[UserBo]> = .failed(failure)
                    if surfaceFailure, let hidden = self.usersLoad.hiddenFailure(of: failed) {
                        self.container.failureNotices.post(failure: hidden) { [weak self] in
                            self?.retry()
                        }
                    }
                    self.usersLoad = self.usersLoad.advance(to: failed)
                }
            } catch {
                // 任务取消静默退出。
            }
        }
    }

    private func cancelAllTasks() {
        loadTask?.cancel()
        loadTask = nil
        for task in unblockTasks.values {
            task.cancel()
        }
        unblockTasks.removeAll()
    }
}
