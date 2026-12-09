import ChogumiModel
import ChogumiNetwork
import Foundation

/// 当前账号 `/v0/me` 共享请求与网页时区解析缓存（同一会话只解析一次，非法或缺失回落 `UTC+8`）。
public final class AccountMe: Sendable {
    private static let defaultWebTimeZone = TimeZone(secondsFromGMT: 8 * 3600)!

    private actor ZoneCache {
        var entry: (session: AccountSession, zone: TimeZone)?

        func zone(for session: AccountSession) -> TimeZone? {
            guard let entry, entry.session == session else { return nil }
            return entry.zone
        }

        func store(session: AccountSession, zone: TimeZone) -> TimeZone {
            if entry?.session != session {
                entry = (session, zone)
            }
            return entry?.zone ?? zone
        }
    }

    private let userAPI: UserAPI
    private let tokenStore: TokenStore
    private let fetches = SharedFetch<AccountSession, MeDTO>()
    private let zoneFetches = SharedFetch<AccountSession, TimeZone>()
    private let zoneCache = ZoneCache()

    public init(userAPI: UserAPI, tokenStore: TokenStore) {
        self.userAPI = userAPI
        self.tokenStore = tokenStore
    }

    public func get(session: AccountSession) async throws -> MeDTO {
        try await fetches.fetch(for: session) {
            let user = try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                try await self.userAPI.getMe(accessToken: token)
            }
            _ = try await self.remember(session: session, zone: Self.timeZone(forHours: user.timeOffset))
            return user
        }
    }

    public func webTimeZone(session: AccountSession) async throws -> TimeZone {
        try await tokenStore.requireCurrent(session)
        if let cached = await zoneCache.zone(for: session) {
            return cached
        }
        return try await zoneFetches.fetch(for: session) {
            if let cached = await self.zoneCache.zone(for: session) {
                return cached
            }
            let fetched = try await outcomeOf {
                Self.timeZone(forHours: try await self.get(session: session).timeOffset)
            }
            let zone = fetched.valueOrNil ?? Self.defaultWebTimeZone
            return try await self.remember(session: session, zone: zone)
        }
    }

    private func remember(session: AccountSession, zone: TimeZone) async throws -> TimeZone {
        try await tokenStore.commitForSession(session) {
            await self.zoneCache.store(session: session, zone: zone)
        }
    }

    private static func timeZone(forHours hours: Int?) -> TimeZone {
        guard let hours, (-18...18).contains(hours),
              let zone = TimeZone(secondsFromGMT: hours * 3600) else {
            return defaultWebTimeZone
        }
        return zone
    }
}
