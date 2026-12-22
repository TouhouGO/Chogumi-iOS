import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 页面持有唯一的读写队列。轮询由可见性驱动，提交期间的回读也走同一份历史。
@MainActor
@Observable
final class DollarsViewModel {
    private let container: AppContainer
    private let owner: AccountSession?
    private let queue = AsyncSerialLock()
    private static let pollInterval = Duration.milliseconds(1_500)

    private(set) var history: Load<DollarsHistory> = .pending
    private(set) var isSending = false
    private(set) var sent = 0
    var text = ""

    init(container: AppContainer) {
        self.container = container
        owner = container.accountSession
    }

    var canSend: Bool {
        history.valueOrNil != nil && !isSending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func watch() async {
        guard let owner, owner.isAuthenticated else { return }
        var failed = false
        if history.valueOrNil == nil { history = .pending }
        do {
            while !Task.isCancelled {
                let failure = try await queue.withLock { @MainActor in
                    try await self.read(owner)
                }
                if let failure {
                    guard history.valueOrNil != nil else { return }
                    if !failed { report(failure) }
                    if failure == .sessionChanged || failure == .notLoggedIn || failure == .rejected(.webLoginRequired) {
                        return
                    }
                }
                failed = failure != nil
                try await Task.sleep(for: failed ? .seconds(10) : Self.pollInterval)
            }
        } catch {
            // 离开页面或切入后台会取消等待中的读操作。
        }
    }

    private func read(_ session: AccountSession) async throws -> Failure? {
        let previous = history.valueOrNil
        let result = try await container.dollarsRepository.read(previous: previous ?? DollarsHistory(), expectedSession: session)
        try Task.checkCancellation()
        guard container.accountSession == session else { return .sessionChanged }
        switch result {
        case .success(let next):
            if next != previous { history = .ready(next) }
            return nil
        case .failed(let failure):
            history = history.advance(to: .failed(failure))
            return failure
        }
    }

    func send() {
        guard canSend, let owner, owner == container.accountSession else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await queue.withLock { @MainActor in
                    try await self.submit(body, session: owner)
                }
            } catch {
                // 取消或换号时保留原文，不补发。
            }
        }
    }

    private func submit(_ body: String, session: AccountSession) async throws {
        guard let before = history.valueOrNil, container.accountSession == session else { return }
        let outcome = try await container.dollarsRepository.post(body, expectedSession: session)
        guard container.accountSession == session else { return }
        if case .failed(let failure) = outcome, !failure.mayHaveReachedServer {
            report(failure)
            return
        }
        for attempt in 0..<2 {
            if attempt > 0 { try await Task.sleep(for: Self.pollInterval) }
            if try await read(session) == .sessionChanged { return }
            if history.valueOrNil?.confirms(previous: before, text: body) == true {
                text = ""
                sent += 1
                return
            }
        }
        container.failureNotices.post(failure: .badResponse, message: "还没确认发言成功，已保留输入。请先查看最新消息，避免重复发送。")
    }

    private func report(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }
}
