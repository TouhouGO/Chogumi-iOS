import Foundation

/// 当前已登录账号的身份（不含令牌）。
public struct SignedInAccount: Sendable, Equatable, Hashable, Codable {
    public let userId: Int
    public let username: String

    public init(userId: Int, username: String) {
        self.userId = userId
        self.username = username
    }

    /// 判断路由或链接里的用户标识（用户名大小写不敏感，或数字 id 字符串）是否指向当前账号。
    public func isMe(_ userKey: String) -> Bool {
        userKey.caseInsensitiveCompare(username) == .orderedSame || userKey == String(userId)
    }
}

/// 本地会话状态，仅表达本机身份恢复与登录状态，不阻塞业务网络。
public enum SessionState: Sendable, Equatable {
    case initializing
    case authenticated(SignedInAccount)
    case unauthenticated
    case initializationError
}

/// 不包含敏感凭据的账户会话边界；`generation` 在登录/登出时递增，刷新令牌不递增。
public struct AccountSession: Sendable, Equatable, Hashable, Codable {
    public static let anonymousViewerId = 0

    public let generation: Int64
    public let userId: Int?
    public let username: String?
    public let hasToken: Bool

    public init(
        generation: Int64 = 0,
        userId: Int? = nil,
        username: String? = nil,
        hasToken: Bool = false
    ) {
        self.generation = generation
        self.userId = userId
        self.username = username
        self.hasToken = hasToken
    }

    public var isAuthenticated: Bool {
        guard hasToken, userId != nil, let username else { return false }
        return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 缓存分区的查看者 id：已登录取账号 id，游客取 `anonymousViewerId`。
    public var viewerId: Int {
        guard isAuthenticated, let userId else { return Self.anonymousViewerId }
        return userId
    }

    public var sessionState: SessionState {
        if isAuthenticated, let userId, let username {
            return .authenticated(SignedInAccount(userId: userId, username: username))
        }
        return .unauthenticated
    }
}

public extension Load where Value == AccountSession {
    /// 应用壳从同一份会话快照派生登录身份和异步操作凭据。
    var sessionState: SessionState {
        switch self {
        case .pending: .initializing
        case .failed: .initializationError
        case .ready(let session, _): session.sessionState
        }
    }
}

/// 本机网页会话（Cookie）的只读就绪状态。
///
/// 仅反映本机存储与加密密钥是否可用，不向站点发起网络验证，也不清理既有密文。
public enum WebSessionStatus: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// 已保存密文且本机密钥可正常解开。
    case ready
    /// 本机未保存网页会话（游客、浏览器授权或手动令牌登录）。
    case absent
    /// 本机存有密文但本机密钥无法解开。
    case unreadable
}
