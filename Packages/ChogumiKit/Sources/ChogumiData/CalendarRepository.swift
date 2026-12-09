import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 每日放送仓库：拉取 `/p1/calendar`、合并条目快照与摘要收藏、全量落库并在输出边界统一过滤 NSFW。
public final class CalendarRepository: Sendable {
    private let nextAPI: NextAPI
    private let database: CacheDatabase
    private let nsfwControl: any NsfwControlling
    private let tokenStore: TokenStore
    private let collectionStore: CollectionStore
    private let clock: any AppClock
    private let changeSubscribers = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

    public init(
        nextAPI: NextAPI,
        database: CacheDatabase,
        nsfwControl: any NsfwControlling = StaticNsfwFilter(showNsfw: false),
        tokenStore: TokenStore,
        collectionStore: CollectionStore,
        clock: any AppClock = SystemClock()
    ) {
        self.nextAPI = nextAPI
        self.database = database
        self.nsfwControl = nsfwControl
        self.tokenStore = tokenStore
        self.collectionStore = collectionStore
        self.clock = clock
    }

    /// 订阅每日放送表本地缓存更新事件（每次网络刷新落库后广播一次）。
    public func observeLocalChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            self.changeSubscribers.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.changeSubscribers.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    /// 仅读本地：返回当前已缓存的整周放送表并按会话 NSFW 偏好过滤（不发网络请求，供放送提醒排程使用）。
    public func cachedCalendar(expectedSession: AccountSession? = nil) async throws -> [Int: [CalendarItemBo]] {
        let session: AccountSession
        if let expectedSession {
            try await tokenStore.requireCurrent(expectedSession)
            session = expectedSession
        } else {
            session = try await tokenStore.session()
        }
        let rows = try await database.calendarItems()
        guard !rows.isEmpty else { return [:] }
        let subjects = try await database.subjects(ids: rows.map(\.subjectId))
        let subjectById = Dictionary(uniqueKeysWithValues: subjects.map { ($0.id, $0.toBo()) })
        let allowNsfw = await nsfwControl.showNsfw(for: session)
        var grouped: [Int: [CalendarItemBo]] = [:]
        for row in rows {
            let subject = subjectById[row.subjectId] ?? SubjectBo(
                id: row.subjectId,
                type: .anime,
                name: row.name,
                nameCn: row.nameCn,
                nsfw: row.nsfw,
                imageLarge: row.imageLarge,
                hasFullDetail: false
            )
            guard allowNsfw || !subject.nsfw else { continue }
            grouped[row.weekday, default: []].append(CalendarItemBo(subject: subject, watchers: row.watchers))
        }
        return grouped
    }

    public func getCalendar(refresh: Bool = false) -> AsyncStream<Load<[Int: [CalendarItemBo]]>> {
        let nextAPI = self.nextAPI
        let database = self.database
        let nsfwControl = self.nsfwControl
        let tokenStore = self.tokenStore
        let collectionStore = self.collectionStore
        let clock = self.clock

        let rawStream = cachedNetworkStream(
            refresh: refresh,
            ttlMillis: CacheTTL.calendarMillis,
            clock: clock,
            readCache: {
                let rows = try await database.calendarItems()
                return rows.isEmpty ? nil : rows
            },
            mapCache: { rows in
                let subjects = try await database.subjects(ids: rows.map(\.subjectId))
                let subjectById = Dictionary(uniqueKeysWithValues: subjects.map { ($0.id, $0.toBo()) })
                var grouped: [Int: [CalendarItemBo]] = [:]
                for row in rows {
                    let subject = subjectById[row.subjectId] ?? SubjectBo(
                        id: row.subjectId,
                        type: .anime,
                        name: row.name,
                        nameCn: row.nameCn,
                        nsfw: row.nsfw,
                        imageLarge: row.imageLarge,
                        hasFullDetail: false
                    )
                    grouped[row.weekday, default: []].append(CalendarItemBo(subject: subject, watchers: row.watchers))
                }
                return grouped
            },
            cachedAtMillis: { rows in
                rows.first?.updatedAtMillis
            },
            fetchNetwork: {
                try await tokenStore.withSessionToken { session, token in
                    let calendarDTO = try await nextAPI.getCalendar(accessToken: token)
                    let allSlimSubjects = calendarDTO.values.flatMap { $0.map(\.subject) }
                    try await collectionStore.mergeP1Interests(subjects: allSlimSubjects, session: session)

                    // 非法星期键不得静默回落成周一，整份按坏响应失败。
                    var parsedDays: [(weekday: Int, items: [P1CalendarItemDTO])] = []
                    for (dayKey, items) in calendarDTO {
                        guard let weekday = Int(dayKey), (1...7).contains(weekday) else {
                            throw Failure.badResponse
                        }
                        parsedDays.append((weekday, items))
                    }
                    parsedDays.sort { $0.weekday < $1.weekday }

                    let now = clock.nowMillis()
                    let flatEntries = parsedDays.flatMap(\.items)
                    let mergedRecords = try await database.mergeSubjects(
                        flatEntries.map { $0.subject.toSnapshot(updatedAtMillis: now) }
                    )
                    var cursor = 0
                    var mapped: [Int: [CalendarItemBo]] = [:]
                    for day in parsedDays {
                        var list: [CalendarItemBo] = []
                        list.reserveCapacity(day.items.count)
                        for entry in day.items {
                            let subject = mergedRecords[cursor].toBo()
                            cursor += 1
                            list.append(CalendarItemBo(subject: subject, watchers: entry.watchers))
                        }
                        mapped[day.weekday] = list
                    }
                    return mapped
                }
            },
            writeCache: { calendar in
                let now = clock.nowMillis()
                var rows: [CalendarItemRecord] = []
                for weekday in calendar.keys.sorted() {
                    for (position, item) in (calendar[weekday] ?? []).enumerated() {
                        rows.append(
                            CalendarItemRecord(
                                weekday: weekday,
                                position: position,
                                subjectId: item.subject.id,
                                name: item.subject.name,
                                nameCn: item.subject.nameCn,
                                imageLarge: item.subject.imageLarge,
                                watchers: item.watchers,
                                updatedAtMillis: now,
                                nsfw: item.subject.nsfw
                            )
                        )
                    }
                }
                try await database.replaceCalendarItems(rows)
                self.broadcastLocalChange()
            }
        )

        // NSFW 过滤唯一边界：缓存存全量，每次输出按当前开关实时过滤。
        return AsyncStream { continuation in
            let task = Task {
                for await load in rawStream {
                    switch load {
                    case .pending:
                        continuation.yield(.pending)
                    case .failed(let failure):
                        continuation.yield(.failed(failure))
                    case .ready(let calendar, let fromCache):
                        let session = (try? await tokenStore.session()) ?? AccountSession(generation: 0, userId: nil, username: nil, hasToken: false)
                        let allowNsfw = await nsfwControl.showNsfw(for: session)
                        var filtered: [Int: [CalendarItemBo]] = [:]
                        for (weekday, items) in calendar {
                            filtered[weekday] = allowNsfw ? items : items.filter { !$0.subject.nsfw }
                        }
                        continuation.yield(.ready(filtered, fromCache: fromCache))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func broadcastLocalChange() {
        let continuations = changeSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(())
        }
    }
}
