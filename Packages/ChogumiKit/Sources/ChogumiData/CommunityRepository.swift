import ChogumiModel
import ChogumiNetwork
import Foundation

/// k 路归并结果：合成的一页、各路剩余缓冲与游标、本页失败的路数，以及跨页累计去重键集。
public struct MergedGroupTopicsPage: Sendable, Equatable {
    public let items: [CommunityTopicBo]
    public let runs: [GroupTopicRun]
    public let failedRuns: Int
    public let seenKeys: Set<String>

    public init(
        items: [CommunityTopicBo],
        runs: [GroupTopicRun],
        failedRuns: Int,
        seenKeys: Set<String> = []
    ) {
        self.items = items
        self.runs = runs
        self.failedRuns = failedRuns
        self.seenKeys = seenKeys
    }
}

/// 将多个小组各自按最后回复倒序的帖子流归并为至多 `size` 条的一页：
///
/// - 最多 `concurrency`（默认 4）路并发补页；
/// - 单路失败不拖垮整页，保留该路原 `nextOffset` 供下一页重试并计入 `failedRuns`；
/// - 途遇 `Failure.sessionChanged` 立即中止并向上抛出，不将旧账号结果混入；
/// - 全部路均失败且合不出任何帖子时抛出首个失败；
/// - 同一帖子在翻页途中被顶到下一页重复出现时按跨页 `seenKeys` 与 `topic.key` 保留先到的一份。
public func mergeNewestGroupTopics(
    runs: [GroupTopicRun],
    size: Int,
    seenKeys initialSeenKeys: Set<String> = [],
    concurrency: Int = CommunityRepository.groupFeedConcurrency,
    fetch: @escaping @Sendable (GroupSummaryBo, Int) async throws -> Outcome<(items: [CommunityTopicBo], nextOffset: Int?)>
) async throws -> MergedGroupTopicsPage {
    var current = runs
    var taken: [CommunityTopicBo] = []
    var seenKeys = initialSeenKeys
    var failed: [String: Failure] = [:]
    var firstFailure: Failure?

    func needsFetch(_ run: GroupTopicRun) -> Bool {
        run.buffered.isEmpty && run.nextOffset != nil && failed[run.group.name] == nil
    }

    while taken.count < size {
        let toFetchIndices = current.indices.filter { needsFetch(current[$0]) }
        if !toFetchIndices.isEmpty {
            let maxParallel = max(1, concurrency)
            let batchResults: [(Int, Outcome<(items: [CommunityTopicBo], nextOffset: Int?)>)] = try await withThrowingTaskGroup(
                of: (Int, Outcome<(items: [CommunityTopicBo], nextOffset: Int?)>).self
            ) { group in
                var cursor = 0
                let initialCount = min(maxParallel, toFetchIndices.count)
                while cursor < initialCount {
                    let runIndex = toFetchIndices[cursor]
                    let run = current[runIndex]
                    let offset = run.nextOffset!
                    cursor += 1
                    group.addTask {
                        (runIndex, try await fetch(run.group, offset))
                    }
                }

                var collected: [(Int, Outcome<(items: [CommunityTopicBo], nextOffset: Int?)>)] = []
                collected.reserveCapacity(toFetchIndices.count)
                while let result = try await group.next() {
                    if case .failed(.sessionChanged) = result.1 {
                        group.cancelAll()
                        throw Failure.sessionChanged
                    }
                    collected.append(result)
                    if cursor < toFetchIndices.count {
                        let runIndex = toFetchIndices[cursor]
                        let run = current[runIndex]
                        let offset = run.nextOffset!
                        cursor += 1
                        group.addTask {
                            (runIndex, try await fetch(run.group, offset))
                        }
                    }
                }
                return collected
            }

            // 按原始小组下标顺序应用失败记录，确保首个失败确定性一致。
            for (runIndex, outcome) in batchResults.sorted(by: { $0.0 < $1.0 }) {
                let run = current[runIndex]
                switch outcome {
                case .success(let fetched):
                    current[runIndex] = GroupTopicRun(
                        group: run.group,
                        buffered: fetched.items,
                        nextOffset: fetched.nextOffset
                    )
                case .failed(let failure):
                    if failure == .sessionChanged {
                        throw failure
                    }
                    if failed[run.group.name] == nil {
                        failed[run.group.name] = failure
                        if firstFailure == nil {
                            firstFailure = failure
                        }
                    }
                }
            }
        }

        var bestIndex: Int?
        var bestUpdatedAt: Int64 = Int64.min
        for index in current.indices {
            guard let head = current[index].buffered.first else { continue }
            if bestIndex == nil || head.updatedAtMillis > bestUpdatedAt {
                bestIndex = index
                bestUpdatedAt = head.updatedAtMillis
            }
        }
        guard let pickedIndex = bestIndex, let topic = current[pickedIndex].buffered.first else {
            break
        }
        if seenKeys.insert(topic.key).inserted {
            taken.append(topic)
        }
        let pickedRun = current[pickedIndex]
        current[pickedIndex] = GroupTopicRun(
            group: pickedRun.group,
            buffered: Array(pickedRun.buffered.dropFirst()),
            nextOffset: pickedRun.nextOffset
        )
    }

    if taken.isEmpty, let firstFailure {
        throw firstFailure
    }
    return MergedGroupTopicsPage(items: taken, runs: current, failedRuns: failed.count, seenKeys: seenKeys)
}

/// 社区帖子流仓库：小组新帖（全站 / 我加入的小组实时 k 路归并）、超展开、我的帖子（我发起的 / 我回复过的）。
public final class CommunityRepository: Sendable {
    public static let rakuenMaxTopics = CommunityAPI.maxRakuenLimit
    public static let groupTopicsPageSize = 20
    public static let groupFeedConcurrency = 4

    private let communityAPI: CommunityAPI
    private let tokenStore: TokenStore
    private let groupRepository: GroupRepository

    public init(
        communityAPI: CommunityAPI,
        tokenStore: TokenStore,
        groupRepository: GroupRepository
    ) {
        self.communityAPI = communityAPI
        self.tokenStore = tokenStore
        self.groupRepository = groupRepository
    }

    /// 小组页新帖流：首页定范围（已登录且有加入小组走实时 k 路归并，未登录或未加入任何小组回落全站）；
    /// 绝不调用服务端缓存滞后的 `mode=joined` 流。
    public func getGroupFeed(
        scope: GroupTopicScope?,
        cursor: GroupFeedCursor = .start,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<GroupFeedPage> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken(knownSession: expectedSession) { session, token in
                let runs: [GroupTopicRun]?
                if let existingRuns = cursor.runs {
                    runs = existingRuns
                } else if scope == .all || token == nil {
                    runs = nil
                } else {
                    let joined = try await self.groupRepository.getJoinedGroups(expectedSession: session)
                    runs = joined.isEmpty ? nil : joined.map { GroupTopicRun(group: $0, buffered: [], nextOffset: 0) }
                }

                if let runs {
                    return try await self.joinedFeed(session: session, runs: runs, seenKeys: cursor.seenKeys)
                } else {
                    return try await self.allGroupsFeed(cursor: cursor, token: token)
                }
            }
        }
    }

    /// 超展开一页：`.group` 走可翻页的全站小组新帖，其余分类一次取到接口上限无下一页。
    public func getRakuen(
        filter: RakuenFilter,
        offset: Int = 0,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<PagedResult<CommunityTopicBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken(knownSession: expectedSession) { _, token in
                guard let wireType = Self.rakuenWireType(filter) else {
                    return try await self.groupTopics(mode: "all", offset: offset, token: token)
                }
                let page = try await self.communityAPI.getRakuenTopics(
                    type: wireType,
                    limit: Self.rakuenMaxTopics,
                    accessToken: token
                )
                let items = page.data.compactMap { $0.toCommunityTopicBo() }
                return PagedResult(items: items, total: items.count, nextOffset: nil)
            }
        }
    }

    /// 我的小组帖子（`.created` 我发起的 / `.replied` 我回复过的），绑定起始登录会话。
    public func getMyTopics(
        scope: GroupTopicScope,
        offset: Int = 0
    ) async throws(CancellationError) -> Outcome<PagedResult<CommunityTopicBo>> {
        let mode: String
        switch scope {
        case .created:
            mode = "created"
        case .replied:
            mode = "replied"
        case .all, .joined:
            return .failed(.badResponse)
        }
        return try await tokenStore.authenticatedOutcome { _, token in
            try await outcomeOf {
                try await self.groupTopics(mode: mode, offset: offset, token: token)
            }
        }
    }

    // MARK: - Private

    private func allGroupsFeed(cursor: GroupFeedCursor, token: String?) async throws -> GroupFeedPage {
        let page = try await groupTopics(mode: "all", offset: cursor.offset, token: token)
        var seen = cursor.seenKeys
        let uniqueItems = page.items.filter { seen.insert($0.key).inserted }
        return GroupFeedPage(
            scope: .all,
            items: uniqueItems,
            next: page.nextOffset.map { GroupFeedCursor(offset: $0, runs: nil, seenKeys: seen) }
        )
    }

    private func joinedFeed(
        session: AccountSession,
        runs: [GroupTopicRun],
        seenKeys: Set<String>
    ) async throws -> GroupFeedPage {
        let merged = try await mergeNewestGroupTopics(
            runs: runs,
            size: Self.groupTopicsPageSize,
            seenKeys: seenKeys,
            concurrency: Self.groupFeedConcurrency
        ) { group, offset in
            try await outcomeOf {
                try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                    let page = try await self.communityAPI.getTopicsOfGroup(
                        name: group.name,
                        limit: Self.groupTopicsPageSize,
                        offset: offset,
                        accessToken: token
                    )
                    let items = page.data.map { $0.toCommunityTopicBo(group: group) }
                    let next = PagedCursor.nextOffset(
                        offset: offset,
                        requestedLimit: Self.groupTopicsPageSize,
                        total: page.total,
                        isEmpty: page.data.isEmpty
                    )
                    return (items: items, nextOffset: next)
                }
            }
        }
        let hasMore = merged.runs.contains { !$0.buffered.isEmpty || $0.nextOffset != nil }
        return GroupFeedPage(
            scope: .joined,
            items: merged.items,
            next: hasMore ? GroupFeedCursor(offset: 0, runs: merged.runs, seenKeys: merged.seenKeys) : nil,
            failedRuns: merged.failedRuns
        )
    }

    private func groupTopics(mode: String, offset: Int, token: String?) async throws -> PagedResult<CommunityTopicBo> {
        let page = try await communityAPI.getGroupTopics(
            mode: mode,
            limit: Self.groupTopicsPageSize,
            offset: offset,
            accessToken: token
        )
        return page.toPagedResult(offset: offset, limit: Self.groupTopicsPageSize) { $0.toCommunityTopicBo() }
    }

    private static func rakuenWireType(_ filter: RakuenFilter) -> String? {
        switch filter {
        case .group: nil
        case .all: "all"
        case .subject: "subject"
        case .episode: "episode"
        case .character: "character"
        case .person: "person"
        }
    }
}
