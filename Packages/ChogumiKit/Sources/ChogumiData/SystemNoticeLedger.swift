import ChogumiModel
import Foundation
import Synchronization

/// 系统通知本地记账快照（仅存本机并排除云备份；损坏或丢失时仅从下一轮重新建立基线）。
public struct SystemNoticeLedgerSnapshot: Codable, Sendable, Equatable {
    public struct CommunityAccountLedger: Codable, Sendable, Equatable {
        public var baseline: Int?
        public var notifiedMessages: Int?
        public var deferredNoticeIds: Set<Int>

        public init(
            baseline: Int? = nil,
            notifiedMessages: Int? = nil,
            deferredNoticeIds: Set<Int> = []
        ) {
            self.baseline = baseline
            self.notifiedMessages = notifiedMessages
            self.deferredNoticeIds = deferredNoticeIds
        }
    }

    public struct AiringPostedLedger: Codable, Sendable, Equatable {
        public var accountId: Int
        public var dateISO: String
        public var subjectIds: Set<Int>

        public init(accountId: Int, dateISO: String, subjectIds: Set<Int>) {
            self.accountId = accountId
            self.dateISO = dateISO
            self.subjectIds = subjectIds
        }
    }

    public var communityByAccount: [Int: CommunityAccountLedger]
    public var airingPosted: AiringPostedLedger?
    public var airingScheduled: [ScheduledAiringEntry]

    public init(
        communityByAccount: [Int: CommunityAccountLedger] = [:],
        airingPosted: AiringPostedLedger? = nil,
        airingScheduled: [ScheduledAiringEntry] = []
    ) {
        self.communityByAccount = communityByAccount
        self.airingPosted = airingPosted
        self.airingScheduled = airingScheduled
    }

    private enum CodingKeys: String, CodingKey {
        case communityByAccount
        case airingPosted
        case airingScheduled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.communityByAccount = (try? container.decodeIfPresent([Int: CommunityAccountLedger].self, forKey: .communityByAccount)) ?? [:]
        self.airingPosted = try? container.decodeIfPresent(AiringPostedLedger.self, forKey: .airingPosted)
        self.airingScheduled = (try? container.decodeIfPresent([ScheduledAiringEntry].self, forKey: .airingScheduled)) ?? []
    }
}

/// 系统通知账本持久化后端协议。
public protocol SystemNoticeLedgerStorageBackend: Sendable {
    func load() throws -> SystemNoticeLedgerSnapshot?
    func save(_ snapshot: SystemNoticeLedgerSnapshot) throws
}

/// 独立 JSON 文件后端（位于 `Application Support/ChogumiCache/chogumi_notice_ledger.json`，排除云备份）。
public struct FileSystemNoticeLedgerBackend: SystemNoticeLedgerStorageBackend {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() throws -> URL {
        let baseDir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return baseDir
            .appending(path: "ChogumiCache", directoryHint: .isDirectory)
            .appending(path: "chogumi_notice_ledger.json")
    }

    public func load() throws -> SystemNoticeLedgerSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw Failure.storage
        }
        return (try? JSONDecoder().decode(SystemNoticeLedgerSnapshot.self, from: data))
            ?? SystemNoticeLedgerSnapshot()
    }

    public func save(_ snapshot: SystemNoticeLedgerSnapshot) throws {
        do {
            let parent = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic])
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            var mutableURL = fileURL
            try mutableURL.setResourceValues(resourceValues)
        } catch {
            throw Failure.storage
        }
    }
}

/// 内存账本后端，供单元测试确定性验证状态与故障分支。
public final class InMemorySystemNoticeLedgerBackend: SystemNoticeLedgerStorageBackend {
    private struct State: Sendable {
        var snapshot: SystemNoticeLedgerSnapshot?
        var loadError: (any Error)?
        var saveError: (any Error)?
    }

    private let state: Mutex<State>

    public init(initial: SystemNoticeLedgerSnapshot? = nil) {
        self.state = Mutex(State(snapshot: initial, loadError: nil, saveError: nil))
    }

    public func setErrors(loadError: (any Error)? = nil, saveError: (any Error)? = nil) {
        state.withLock {
            $0.loadError = loadError
            $0.saveError = saveError
        }
    }

    public func load() throws -> SystemNoticeLedgerSnapshot? {
        try state.withLock {
            if let error = $0.loadError { throw error }
            return $0.snapshot
        }
    }

    public func save(_ snapshot: SystemNoticeLedgerSnapshot) throws {
        try state.withLock {
            if let error = $0.saveError { throw error }
            $0.snapshot = snapshot
        }
    }
}

/// 系统通知本地记账中心：
/// - 社区提醒按账号记录最大已处理 ID（`baseline`）、未读短信基线（`notifiedMessages`）与待补发提醒集合（`deferredNoticeIds`）；
/// - 放送提醒记录当前账号在某放送日已投递的作品集合（每日汇总记为 `digestSubjectId = 0`）。
public actor SystemNoticeLedger {
    /// 每日汇总在放送账本中占用的虚拟作品 ID（真实作品 ID 恒为正整数）。
    public static let digestSubjectId = 0

    private let backend: any SystemNoticeLedgerStorageBackend
    private var cached: SystemNoticeLedgerSnapshot?

    public init(backend: any SystemNoticeLedgerStorageBackend = InMemorySystemNoticeLedgerBackend()) {
        self.backend = backend
    }

    public func noticeBaseline(accountId: Int) throws -> Int? {
        try loadSnapshot().communityByAccount[accountId]?.baseline
    }

    public func notifiedMessages(accountId: Int) throws -> Int? {
        try loadSnapshot().communityByAccount[accountId]?.notifiedMessages
    }

    public func deferredNotices(accountId: Int) throws -> Set<Int> {
        try loadSnapshot().communityByAccount[accountId]?.deferredNoticeIds ?? []
    }

    /// 记下一轮社区提醒结果：`messages == nil` 时保留上一轮未读短信基线（本轮读取或投递未完成）。
    public func recordRound(
        accountId: Int,
        baseline: Int,
        messages: Int?,
        deferred: Set<Int>
    ) throws {
        var snapshot = try loadSnapshot()
        var entry = snapshot.communityByAccount[accountId] ?? .init()
        entry.baseline = baseline
        entry.deferredNoticeIds = deferred
        if let messages {
            entry.notifiedMessages = messages
        }
        snapshot.communityByAccount[accountId] = entry
        try persist(snapshot)
    }

    /// 关闭社区提醒、退出登录或切换账号时清空全部账号基线，再次打开时仅从那一刻起的新未读开始推送。
    public func forgetCommunity() throws {
        var snapshot = try loadSnapshot()
        guard !snapshot.communityByAccount.isEmpty else { return }
        snapshot.communityByAccount.removeAll()
        try persist(snapshot)
    }

    public func airingPosted(accountId: Int, date: BangumiSite.CalendarDay) throws -> Set<Int> {
        guard let record = try loadSnapshot().airingPosted,
              record.accountId == accountId,
              record.dateISO == date.isoDateString else {
            return []
        }
        return record.subjectIds
    }

    public func markAiringPosted(
        accountId: Int,
        date: BangumiSite.CalendarDay,
        subjectId: Int
    ) throws {
        var snapshot = try loadSnapshot()
        let dateISO = date.isoDateString
        var ids: Set<Int>
        if let existing = snapshot.airingPosted,
           existing.accountId == accountId,
           existing.dateISO == dateISO {
            ids = existing.subjectIds
        } else {
            ids = []
        }
        ids.insert(subjectId)
        snapshot.airingPosted = .init(accountId: accountId, dateISO: dateISO, subjectIds: ids)
        try persist(snapshot)
    }

    public func airingScheduledEntries() throws -> [ScheduledAiringEntry] {
        try loadSnapshot().airingScheduled
    }

    public func replaceAiringScheduled(_ entries: [ScheduledAiringEntry]) throws {
        var snapshot = try loadSnapshot()
        guard snapshot.airingScheduled != entries else { return }
        snapshot.airingScheduled = entries
        try persist(snapshot)
    }

    public func forgetAiring() throws {
        var snapshot = try loadSnapshot()
        guard snapshot.airingPosted != nil || !snapshot.airingScheduled.isEmpty else { return }
        snapshot.airingPosted = nil
        snapshot.airingScheduled.removeAll()
        try persist(snapshot)
    }

    private func loadSnapshot() throws -> SystemNoticeLedgerSnapshot {
        if let cached {
            return cached
        }
        let loaded = try backend.load() ?? SystemNoticeLedgerSnapshot()
        cached = loaded
        return loaded
    }

    private func persist(_ snapshot: SystemNoticeLedgerSnapshot) throws {
        try backend.save(snapshot)
        cached = snapshot
    }
}
