import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 同一账号会话内，重新进入页面要接着观察仍在发送的队列、草稿和回执。
/// 页面和任务都离开后即释放。组件授权由各自的页面持有，永不跨页面复用。
@MainActor
@Observable
final class DollarsRoomState {
    let owner: AccountSession?
    let queue = AsyncSerialLock()
    private let storageKey: String
    var history: Load<DollarsHistory> = .pending
    var upload: (id: UUID, task: Task<Void, Never>)?
    var activePosts: [UUID] = []
    private(set) var rows: [DollarsMessage] = []
    private(set) var lines: [DollarsLine] = []
    private(set) var firstUnread: String?
    @ObservationIgnored private var didMarkUnread = false
    private(set) var parents: [Int64: DollarsMessage] = [:]
    private(set) var presenceIDs: Set<Int> = []
    private(set) var editGeneration: UInt64 = 0
    var notes: DollarsNotes {
        didSet {
            if notes.draft != oldValue.draft || notes.reply != oldValue.reply ||
                notes.mentions != oldValue.mentions || notes.masked != oldValue.masked {
                editGeneration &+= 1
            }
            if notes.blocked != oldValue.blocked { rebuildRows() }
        }
    }

    init(owner: AccountSession?) {
        self.owner = owner
        let key = "dollars.room.\(owner?.userId ?? 0)"
        storageKey = key
        if let raw = UserDefaults.standard.data(forKey: key), let stored = try? JSONDecoder().decode(DollarsNotes.self, from: raw) {
            notes = stored
        } else {
            notes = DollarsNotes()
        }
    }

    func persist(_ value: DollarsNotes) throws {
        let encoded = try JSONEncoder().encode(value)
        UserDefaults.standard.set(encoded, forKey: storageKey)
        guard UserDefaults.standard.data(forKey: storageKey) == encoded else { throw Failure.storage }
    }

    func receive(_ next: DollarsHistory, updating updated: inout DollarsNotes) {
        guard next != history.valueOrNil else { return }
        for row in next.messages {
            guard let id = row.roomID else { continue }
            let previous = parents[id]
            guard row.removed || (previous != nil && previous?.id != row.id) else { continue }
            updated.applyRevision(from: previous, to: row)
            if let previous, firstUnread == previous.id { firstUnread = row.removed ? nil : row.id }
        }
        history = .ready(next)
        rebuildRows()
    }

    private func rebuildRows() {
        let blocked = notes.blocked
        rows = history.valueOrNil?.messages.filter { !$0.removed && !blocked.contains($0.uid) } ?? []
        parents = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.roomID.map { ($0, row) } })
        presenceIDs = Set(rows.lazy.map(\.uid).filter { [owner] in $0 > 0 && $0 != owner?.userId })
        if !didMarkUnread, !rows.isEmpty {
            didMarkUnread = true
            if let read = notes.read, let index = rows.firstIndex(where: { $0.id == read }), index + 1 < rows.count {
                firstUnread = rows[index + 1].id
            }
        }
        // 草稿每次击键都会改变，只有可见记录变化时才重新计算跨日和分组。
        lines = DollarsLine.group(rows, firstUnread: firstUnread, zone: BangumiSite.displayTimeZone)
    }
}

@MainActor
@Observable
final class DollarsViewModel {
    private let container: AppContainer
    private let room: DollarsRoomState
    private var owner: AccountSession? { room.owner }
    private var cooldown = 0
    private var ticks = 0
    private var identity: DollarsIdentity?
    private var authorizationGeneration = 0
    @ObservationIgnored private var presenceGeneration = 0
    private(set) var online: Set<Int>?
    private(set) var busy = false

    init(container: AppContainer) {
        self.container = container
        if let current = container.dollarsRoom, current.owner == container.accountSession {
            room = current
        } else {
            room = DollarsRoomState(owner: container.accountSession)
            container.dollarsRoom = room
        }
    }

    var history: Load<DollarsHistory> { room.history }
    var uploadingID: UUID? { room.upload?.id }
    var isSending: Bool { uploadingID != nil }
    var activePosts: [UUID] { room.activePosts }
    var rows: [DollarsMessage] { room.rows }
    var lines: [DollarsLine] { room.lines }
    var firstUnread: String? { room.firstUnread }
    var notes: DollarsNotes {
        get { room.notes }
        set {
            guard newValue != room.notes, owner == container.accountSession, viewer > 0 else { return }
            room.notes = newValue
            do { try room.persist(newValue) } catch { report(.storage) }
        }
    }

    var viewer: Int { owner?.userId ?? 0 }
    var connected: Bool { notes.enhanced == true && history.valueOrNil?.connected == true }
    var authorized: Bool { identity != nil && owner == container.accountSession }
    var presenceMode: Bool? { owner == container.accountSession && connected ? notes.sharePresence : nil }
    var webSessionBridge: WebSessionBridge { container.webSessionBridge }
    var lastID: String? { notes.outbox.last?.id.uuidString ?? rows.last?.id }

    func parent(_ id: Int64?) -> DollarsMessage? {
        id.flatMap { room.parents[$0] }
    }

    func block(_ message: DollarsMessage) {
        guard !message.mine, message.uid > 0, rows.contains(where: { $0.id == message.id }) else { return }
        var next = notes
        if parent(next.reply)?.uid == message.uid { next.reply = nil }
        next.blocked.insert(message.uid)
        notes = next
    }

    func addressed(_ message: DollarsMessage) -> Bool {
        !message.mine && (message.mentions(viewer) || parent(message.replyTo)?.mine == true)
    }

    /// 订阅者随可见消息集合增减。共享选择改变时由页面取消整个任务，旧连接不能回写新名单。
    func watchPresence() async {
        guard let owner, let share = presenceMode, !Task.isCancelled else { return }
        presenceGeneration &+= 1
        let generation = presenceGeneration
        defer { if generation == presenceGeneration { online = nil } }
        while !Task.isCancelled && share == presenceMode && generation == presenceGeneration {
            let users = Observations { [room] in room.presenceIDs }
            do {
                try await container.dollarsRepository.observePresence(
                    container.dollarsPresence, session: owner, share: share, users: users
                ) { [weak self] current in
                    await self?.receivePresence(current, generation: generation, share: share)
                }
            } catch is CancellationError { return }
            catch Failure.sessionChanged { return }
            catch { /* 在线服务不可用不影响聊天收发。 */ }
            guard !Task.isCancelled, generation == presenceGeneration else { return }
            online = nil
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
        }
    }

    private func receivePresence(_ current: Set<Int>, generation: Int, share: Bool) {
        guard !Task.isCancelled, generation == presenceGeneration, presenceMode == share else { return }
        online = current
    }

    func watch() async {
        guard let owner, owner.isAuthenticated else { return }
        if history.valueOrNil == nil { room.history = .pending }
        var failed = false
        do {
            while !Task.isCancelled {
                let error = try await room.queue.withLock { @MainActor in try await self.refresh(owner) }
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
            var updated = notes
            if older { updated.beforePaging(before) }
            else { updated.reconcile(next) }
            room.receive(next, updating: &updated)
            if updated != notes { notes = updated }
            return nil
        case .failed(let failure):
            if component, var cached = history.valueOrNil, cached.connected {
                // 组件和原站都失败时保留已读消息，并停止在线订阅与组件写入。
                cached.connected = false
                room.history = .ready(cached)
            } else {
                room.history = history.advance(to: .failed(failure))
            }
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
                let failure = try await room.queue.withLock { @MainActor in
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

    @discardableResult
    private func perform(_ operation: @escaping @MainActor () async throws -> Void) -> Task<Void, Never> {
        Task {
            do { try await operation() }
            catch is CancellationError { return }
            catch { report(.badResponse) }
        }
    }

    func logout() {
        authorizationGeneration &+= 1
        identity = nil
    }

    func reportComponent(_ error: Failure, to notices: FailureNoticeCenter? = nil) {
        guard owner == container.accountSession, error != .sessionChanged else { return }
        if case .http(401, _) = error {
            (notices ?? container.failureNotices).post(failure: error, message: "Re:Dollars 授权已失效，请重新授权组件。")
        } else if let notices {
            notices.post(failure: error)
        } else {
            report(error)
        }
    }

    func authorize(_ token: String, oauth: Bool) async throws(CancellationError) -> Failure? {
        guard let owner, owner == container.accountSession, !busy, notes.enhanced == true else { return .sessionChanged }
        let generation = authorizationGeneration
        busy = true
        defer { busy = false }
        let result = try await container.dollarsRepository.authorize(token, oauth: oauth, session: owner)
        guard !Task.isCancelled, generation == authorizationGeneration, owner == container.accountSession,
              notes.enhanced == true else { throw CancellationError() }
        switch result {
        case .success(let verified): identity = verified; return nil
        case .failed(let failure): return failure
        }
    }

    func canManage(_ message: DollarsMessage) -> Bool {
        connected && owner == container.accountSession && message.canManage(viewer: viewer)
    }

    func revise(_ message: DollarsMessage, replacement: String?, completion: @escaping @MainActor (Failure?) -> Void) {
        guard let owner, canManage(message), let identity, !busy else { completion(.badResponse); return }
        let generation = authorizationGeneration
        busy = true
        Task {
            defer { busy = false }
            do {
                let failure: Failure? = try await room.queue.withLock { @MainActor [self] in
                    guard generation == authorizationGeneration, canManage(message),
                          let row = parent(message.roomID), row.id == message.id,
                          let before = history.valueOrNil else { return .badResponse }
                    let outcome = try await container.dollarsRepository.revise(
                        row, replacement: replacement, identity: identity, expectedSession: owner
                    )
                    guard owner == container.accountSession, generation == authorizationGeneration else { return .sessionChanged }
                    switch outcome {
                    case .success(let updated):
                        // 即使修改的是最近一页以外的消息，也应立即生效。网络等待期间允许修改下一条草稿。
                        var current = notes
                        room.receive(before.merging([updated]), updating: &current)
                        if current != notes { notes = current }
                        return nil
                    case .failed(let failure):
                        if case .http(401, _) = failure { logout() }
                        return failure
                    }
                }
                completion(failure)
            } catch is CancellationError { completion(.interrupted) }
            catch { completion(.badResponse) }
        }
    }

    func react(_ id: Int64, emoji: String) {
        guard let owner, let identity, !busy, connected else { return }
        let generation = authorizationGeneration
        busy = true
        perform { [self] in
            defer { busy = false }
            let result = try await container.dollarsRepository.react(id: id, emoji: emoji, identity: identity, expectedSession: owner)
            guard owner == container.accountSession, generation == authorizationGeneration else { return }
            switch result {
            case .success:
                let failure = try await room.queue.withLock { @MainActor in try await self.refresh(owner, force: true) }
                if let failure { report(failure) }
            case .failed(let failure):
                if case .http(401, _) = failure { logout() }
                reportComponent(failure)
            }
        }
    }

    func send(
        file: Data?, audio: Bool, attachmentID: UUID,
        submitted: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        guard let owner, owner == container.accountSession, history.valueOrNil != nil, !isSending,
              !notes.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || file != nil,
              notes.reply == nil || (connected && parent(notes.reply) != nil) else { return }
        let snapshot = notes
        let generation = room.editGeneration
        let enhanced = connected
        guard let file else {
            enqueue(snapshot.wire(attachment: nil, connected: enhanced), generation: generation, submitted: submitted)
            return
        }
        guard enhanced else { return }
        let task = perform { [self] in
            defer {
                if uploadingID == attachmentID { room.upload = nil }
            }
            try Task.checkCancellation()
            let result = try await container.dollarsRepository.upload(file, audio: audio, identity: identity, session: owner)
            // 已取消的上传即使返回了链接，也不能再进入公开发言队列。
            guard !Task.isCancelled, uploadingID == attachmentID, owner == container.accountSession else { return }
            switch result {
            case .success(let tag):
                guard connected, snapshot.reply == nil || parent(snapshot.reply) != nil else {
                    report(.badResponse)
                    return
                }
                enqueue(snapshot.wire(attachment: tag, connected: enhanced), generation: generation, submitted: submitted)
            case .failed(let failure): report(failure)
            }
        }
        room.upload = (attachmentID, task)
    }

    func cancelUpload(_ id: UUID) {
        guard let upload = room.upload, upload.id == id else { return }
        room.upload = nil
        upload.task.cancel()
    }

    private func enqueue(_ wire: String, generation: UInt64, submitted: @MainActor () -> Void) {
        var next = notes
        do {
            let id = try next.stage(wire, clearDraft: generation == room.editGeneration, persist: room.persist)
            room.notes = next
            submitted()
            deliver(id)
        } catch { report(.storage) }
    }

    func dismissPost(_ id: UUID) {
        guard !activePosts.contains(id) else { return }
        notes.dismiss(id)
    }

    /// 一次只运行一个发送任务，每条与轮询共用同一把锁。附件上传、下一条编辑和存稿不占用它。
    func deliver(_ id: UUID) {
        guard let owner, owner == container.accountSession, !activePosts.contains(id),
              notes.outbox.contains(where: { $0.id == id && $0.canRetry }) else { return }
        room.activePosts.append(id)
        guard activePosts.count == 1 else { return }
        perform { [self] in
            defer { room.activePosts.removeAll() }
            while let current = activePosts.first, owner == container.accountSession {
                try await room.queue.withLock { @MainActor in try await self.submit(current, session: owner) }
                room.activePosts.removeFirst()
            }
        }
    }

    private func submit(_ id: UUID, session: AccountSession) async throws {
        guard session == container.accountSession, history.valueOrNil != nil,
              let post = notes.outbox.first(where: { $0.id == id && $0.canRetry }) else { return }
        let outcome = try await container.dollarsRepository.post(post.wire, session: session) { @MainActor [self] in
            // 账号核验期间保留重试资格。只在提交前落盘基线，不能覆盖核验期间的新草稿。
            guard session == container.accountSession else { throw Failure.sessionChanged }
            var next = notes
            guard let history = history.valueOrNil,
                  try next.prepare(id, history: history, persist: room.persist) == post.wire else { throw Failure.storage }
            room.notes = next
        }
        guard session == container.accountSession else { return }
        if case .failed(let error) = outcome {
            if !error.mayHaveReachedServer { notes.reject(id) }
            if notes.outbox.contains(where: { $0.id == id && $0.canRetry }) {
                report(error)
                return
            }
        }
        // 只立即读一次原站，迟到的回执留给前台轮询，不阻塞下一条发言。
        _ = try await refresh(session, site: true)
    }

    func report(_ error: Failure) {
        if error == .notLoggedIn { container.requestLogin() }
        else if error != .sessionChanged && owner == container.accountSession { container.failureNotices.post(failure: error) }
    }
}
