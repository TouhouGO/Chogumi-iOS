import ChogumiModel
import ChogumiNetwork
import Foundation

/// 当前账号关注的人（bgm.tv 单向「好友」）：逐页拉取 `/p1/users/{username}/friends` 并在本地按账号缓存，
/// 经 `WriteFence` 确保写前旧读绝不覆盖加/解除好友后的最新名单。
public final class FriendsRepository: Sendable {
    public static let pageLimit = 100
    public static let staleMillis: Int64 = 60 * 60 * 1000

    private let store: ObservableSocialListStore
    private let userAPI: UserAPI
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let fence = WriteFence<[UserBo]>()

    public init(
        backend: any SocialListStorageBackend = InMemorySocialListBackend(),
        userAPI: UserAPI,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.store = ObservableSocialListStore(backend: backend)
        self.userAPI = userAPI
        self.tokenStore = tokenStore
        self.clock = clock
    }

    /// 跟随当前登录会话输出关注名单；游客与未缓存时先发 `.none`，缓存缺失或超过 1 小时在后台重读。
    public func changes() -> AsyncStream<Friends> {
        AsyncStream { continuation in
            let task = Task {
                let sessionStream = await self.tokenStore.sessionsWhenAvailable()
                var innerTask: Task<Void, Never>?
                let emitter = SessionGatedEmitter(continuation: continuation)

                for await session in sessionStream {
                    if Task.isCancelled { break }
                    innerTask?.cancel()
                    let sessionToken = emitter.nextSessionToken()
                    guard session.isAuthenticated, let userId = session.userId else {
                        emitter.emit(.none, token: sessionToken)
                        continue
                    }

                    innerTask = Task {
                        do {
                            let existing = try await self.store.entry(for: userId)
                            if Task.isCancelled { return }
                            emitter.emit(existing.map { Friends(ids: Set($0.ids)) } ?? .none, token: sessionToken)

                            let isStale = existing.map {
                                self.clock.nowMillis() - $0.fetchedAtMillis > Self.staleMillis
                            } ?? true
                            if isStale {
                                Task {
                                    _ = try? await outcomeOf {
                                        _ = try await self.fetch(session: session)
                                    }
                                }
                            }

                            let updates = try await self.store.observe(userId: userId)
                            for await entry in updates {
                                if Task.isCancelled { break }
                                emitter.emit(Friends(ids: Set(entry.ids)), token: sessionToken)
                            }
                        } catch {
                            // 存储读取失败时停止本账号推送，换号后由外层会话流恢复。
                        }
                    }
                }
                innerTask?.cancel()
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 加好友 / 解除好友在服务端完成后调用：作废写前在途读取并重读落盘最新名单。
    @discardableResult
    public func confirmWrite(session: AccountSession) async throws -> Friends {
        try await fence.write(for: session)
        let list = try await fetch(session: session)
        return Friends(ids: Set(list.map(\.id)))
    }

    /// 读取当前账号关注的全部用户列表（写信选收件人等场景），同时更新本地好友名单缓存。
    public func users() async throws(CancellationError) -> Outcome<[UserBo]> {
        try await tokenStore.authenticatedOutcome { session, _ in
            try await outcomeOf {
                try await self.fetch(session: session)
            }
        }
    }

    private func fetch(session: AccountSession) async throws -> [UserBo] {
        guard let userId = session.userId, let username = session.username else {
            throw Failure.notLoggedIn
        }
        return try await fence.read(
            for: session,
            fetch: {
                try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                    try await fetchAllPages(limit: Self.pageLimit) { offset, limit in
                        try await self.userAPI.getFriends(
                            username: username,
                            limit: limit,
                            offset: offset,
                            accessToken: token
                        ).toSlice()
                    }.map { $0.toBo() }
                }
            },
            publish: { users in
                try await self.tokenStore.commitForSession(session) {
                    try await self.store.save(
                        userId: userId,
                        entry: StoredSocialListEntry(
                            ids: users.map(\.id),
                            fetchedAtMillis: self.clock.nowMillis()
                        )
                    )
                }
            }
        )
    }
}
