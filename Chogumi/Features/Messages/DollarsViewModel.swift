import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

struct RoomNotes: Codable, Equatable {
    var enhanced: Bool?
    var draft = ""
    var reply: Int64?
    var masked = false
    var mentions: [String: Int] = [:]
    var read: String?
    var anchor: String?
    var blocked: Set<Int> = []
    var saved: Set<String> = []
    var alerts = 1
    var pending: String?
    var seen: Set<String> = []
    var rejected = false

    mutating func clearReceipt() {
        pending = nil
        seen = []
        rejected = false
    }

    func wire(attachment: String?, connected: Bool) -> String {
        var body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if connected {
            body.append(" ")
            for (name, uid) in mentions.sorted(by: { $0.key.count > $1.key.count })
            where uid > 0 && !name.contains("[") && !name.contains("]") {
                body = body.replacingOccurrences(of: "@\(name) ", with: "[user=\(uid)]\(name)[/user] ")
            }
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if masked && !body.isEmpty { body = "[mask]\(body)[/mask]" }
        if let attachment { body += (body.isEmpty ? "" : "\n") + attachment }
        return (reply.map { "[quote=\($0)][/quote]" } ?? "") + body
    }
}

@MainActor
@Observable
final class DollarsViewModel {
    private let container: AppContainer
    private let owner: AccountSession?
    private let queue = AsyncSerialLock()
    private let storageKey: String
    private var cooldown = 0
    private var ticks = 0
    private var identity: (token: String, nickname: String)?
    private(set) var history: Load<DollarsHistory> = .pending
    private(set) var isSending = false
    private(set) var busy = false
    private(set) var sent = 0
    var notes: RoomNotes {
        didSet {
            guard notes != oldValue, owner == container.accountSession, viewer > 0 else { return }
            do {
                UserDefaults.standard.set(try JSONEncoder().encode(notes), forKey: storageKey)
            } catch {
                report(.storage)
            }
        }
    }

    init(container: AppContainer) {
        self.container = container
        owner = container.accountSession
        let key = "dollars.room.\(container.accountSession?.userId ?? 0)"
        storageKey = key
        if let raw = UserDefaults.standard.data(forKey: key), let stored = try? JSONDecoder().decode(RoomNotes.self, from: raw) {
            notes = stored
        } else {
            notes = RoomNotes()
        }
    }

    var viewer: Int { owner?.userId ?? 0 }
    var connected: Bool { notes.enhanced == true && history.valueOrNil?.connected == true }
    var authorized: Bool { identity != nil }
    var rows: [DollarsMessage] {
        history.valueOrNil?.messages.filter { !$0.removed && !notes.blocked.contains($0.uid) } ?? []
    }

    func parent(_ id: Int64?) -> DollarsMessage? {
        guard let id, let row = history.valueOrNil?.resolve(id), !notes.blocked.contains(row.uid) else { return nil }
        return row
    }

    func addressed(_ message: DollarsMessage) -> Bool {
        !message.mine && (message.mentions(viewer) || parent(message.replyTo)?.mine == true)
    }

    func watch() async {
        guard let owner, owner.isAuthenticated else { return }
        if history.valueOrNil == nil { history = .pending }
        var failed = false
        do {
            while !Task.isCancelled {
                let error = try await queue.withLock { @MainActor in try await self.refresh(owner) }
                if let error {
                    guard history.valueOrNil != nil, error != .sessionChanged else { return }
                    if !failed { report(error) }
                }
                failed = error != nil
                try await Task.sleep(for: failed ? .seconds(10) : connected ? .seconds(3) : .milliseconds(1_500))
            }
        } catch is CancellationError {
            return
        } catch {
            report(.badResponse)
        }
    }

    private func refresh(_ session: AccountSession, force: Bool = false, older: Bool = false, site: Bool = false) async throws -> Failure? {
        guard session == container.accountSession else { return .sessionChanged }
        let before = history.valueOrNil ?? DollarsHistory()
        let component = notes.enhanced == true && !site && (cooldown == 0 || force || older)
        if cooldown > 0 { cooldown -= 1 }
        if component { ticks += 1 }
        let service = container.dollarsRepository
        var result = try await service.timeline(before, session: session, component: component, older: older,
                                                refresh: force || ticks.isMultiple(of: 10))
        try Task.checkCancellation()
        if case .failed(let failure) = result, component {
            if older || failure == .sessionChanged { return failure }
            cooldown = 12
            result = try await service.timeline(before, session: session, component: false)
        }
        try Task.checkCancellation()
        guard session == container.accountSession else { return .sessionChanged }
        if component && notes.enhanced != true { return nil }
        switch result {
        case .success(var next):
            if site { next.connected = before.connected }
            if next.connected { cooldown = 0 }
            if next != history.valueOrNil { history = .ready(next) }
            if let wire = notes.pending, !notes.rejected, next.messages.contains(where: {
                $0.mine && !$0.removed && !notes.seen.contains($0.id) && $0.body.trimmingCharacters(in: .whitespacesAndNewlines) == wire
            }) {
                notes.clearReceipt()
                sent += 1
            }
            return nil
        case .failed(let failure):
            history = history.advance(to: .failed(failure))
            return failure
        }
    }

    func voice(_ url: URL) async -> Data? {
        guard connected, let owner, owner == container.accountSession else { return nil }
        guard case .success(let bytes) = try? await container.dollarsRepository.voice(url, session: owner),
              connected, owner == container.accountSession else { return nil }
        return bytes
    }

    func selectService(_ enabled: Bool) {
        if notes.enhanced == enabled { refreshNow(); return }
        cooldown = 0
        notes.enhanced = enabled
        if !enabled { logout() }
    }

    func refreshNow(older: Bool = false) {
        guard let owner, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let failure = try await queue.withLock { @MainActor in
                    try await self.refresh(owner, force: true, older: older)
                }
                if let failure { report(failure) }
            } catch is CancellationError {
                return
            } catch {
                report(.badResponse)
            }
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await operation() }
            catch is CancellationError { return }
            catch { report(.badResponse) }
        }
    }

    func logout() { identity = nil }

    func authorize(_ token: String) {
        guard let owner, !busy, connected else { return }
        busy = true
        perform { [self] in
            defer { busy = false }
            let result = try await container.dollarsRepository.authorize(token, session: owner)
            guard owner == container.accountSession, notes.enhanced == true else { return }
            switch result {
            case .success(let nickname): identity = (token, nickname)
            case .failed(let failure): report(failure)
            }
        }
    }

    func react(_ id: Int64, emoji: String) {
        guard let owner, let identity, !busy, connected else { return }
        busy = true
        perform { [self] in
            defer { busy = false }
            let result = try await container.dollarsRepository.react(id: id, emoji: emoji, token: identity.token,
                                                                      nickname: identity.nickname, expectedSession: owner)
            guard owner == container.accountSession else { return }
            switch result {
            case .success:
                let failure = try await queue.withLock { @MainActor in try await self.refresh(owner, force: true) }
                if let failure { report(failure) }
            case .failed(let failure): report(failure)
            }
        }
    }

    func send(file: Data? = nil, audio: Bool = false, retry: Bool = false) {
        guard let owner, owner == container.accountSession, history.valueOrNil != nil, !isSending,
              retry ? notes.rejected && notes.pending != nil : notes.pending == nil else { return }
        let snapshot = notes
        if !retry {
            guard !snapshot.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || file != nil else { return }
            guard file == nil || connected, snapshot.reply == nil || (connected && parent(snapshot.reply) != nil) else { return }
        }
        isSending = true
        perform { [self] in
            defer { isSending = false }
            var attachment: String?
            if let file {
                let result = try await container.dollarsRepository.upload(file, audio: audio, token: identity?.token, session: owner)
                guard owner == container.accountSession else { return }
                switch result {
                case .success(let tag): attachment = tag
                case .failed(let failure):
                    report(failure)
                    return
                }
            }
            let wire = snapshot.pending ?? snapshot.wire(attachment: attachment, connected: connected)
            try await queue.withLock { @MainActor in
                try await self.submit(wire, retry: retry, session: owner)
            }
        }
    }

    private func submit(_ wire: String, retry: Bool, session: AccountSession) async throws {
        guard let before = history.valueOrNil, session == container.accountSession else { return }
        var next = notes
        next.pending = wire
        next.rejected = false
        next.seen = Set(before.messages.filter { $0.mine && $0.body.trimmingCharacters(in: .whitespacesAndNewlines) == wire }.map(\.id))
        if !retry {
            next.draft = ""
            next.masked = false
            next.mentions = [:]
            next.reply = nil
        }
        notes = next
        let outcome = try await container.dollarsRepository.post(wire, session: session)
        guard session == container.accountSession else { return }
        if case .failed(let error) = outcome, !error.mayHaveReachedServer {
            notes.rejected = true
            report(error)
            return
        }
        if try await refresh(session, site: true) == .sessionChanged || notes.pending == nil { return }
        try await Task.sleep(for: .milliseconds(1_500))
        _ = try await refresh(session, force: true)
    }

    func report(_ error: Failure) {
        if error == .notLoggedIn { container.requestLogin() }
        else if error != .sessionChanged && owner == container.accountSession { container.failureNotices.post(failure: error) }
    }
}
