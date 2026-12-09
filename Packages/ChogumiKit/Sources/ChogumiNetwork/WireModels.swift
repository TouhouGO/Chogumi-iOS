import Foundation

public func bangumiJSONDecoder() -> JSONDecoder {
    JSONDecoder()
}

public func bangumiJSONEncoder() -> JSONEncoder {
    JSONEncoder()
}

/// bangumi API / OAuth 错误响应体。
public struct ErrorDetailDTO: Decodable, Sendable, Equatable {
    public let title: String?
    public let description: String?
    public let message: String?
    public let error: String?
    public let errorDescription: String?
    public let code: String?

    enum CodingKeys: String, CodingKey {
        case title
        case description
        case message
        case error
        case errorDescription = "error_description"
        case code
    }

    public init(
        title: String? = nil,
        description: String? = nil,
        message: String? = nil,
        error: String? = nil,
        errorDescription: String? = nil,
        code: String? = nil
    ) {
        self.title = title
        self.description = description
        self.message = message
        self.error = error
        self.errorDescription = errorDescription
        self.code = code
    }
}

/// `POST /oauth/access_token` 请求体（换码与刷新共用）。
public struct TokenRequestDTO: Encodable, Sendable, Equatable {
    public let clientId: String
    public let clientSecret: String
    public let grantType: String
    public let code: String?
    public let redirectUri: String?
    public let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case clientId = "client_id"
        case clientSecret = "client_secret"
        case grantType = "grant_type"
        case code
        case redirectUri = "redirect_uri"
        case refreshToken = "refresh_token"
    }

    public init(
        clientId: String,
        clientSecret: String,
        grantType: String,
        code: String? = nil,
        redirectUri: String? = nil,
        refreshToken: String? = nil
    ) {
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.grantType = grantType
        self.code = code
        self.redirectUri = redirectUri
        self.refreshToken = refreshToken
    }
}

/// OAuth 令牌端点响应（换码时服务端返回整型 `user_id`，刷新令牌时省略 `user_id`）。
public struct TokenResponseDTO: Decodable, Sendable, Equatable {
    public let accessToken: String
    public let expiresIn: Int64
    public let tokenType: String?
    public let scope: String?
    public let refreshToken: String
    public let userId: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case tokenType = "token_type"
        case scope
        case refreshToken = "refresh_token"
        case userId = "user_id"
    }

    public init(
        accessToken: String,
        expiresIn: Int64 = 0,
        tokenType: String? = nil,
        scope: String? = nil,
        refreshToken: String = "",
        userId: String = ""
    ) {
        self.accessToken = accessToken
        self.expiresIn = expiresIn
        self.tokenType = tokenType
        self.scope = scope
        self.refreshToken = refreshToken
        self.userId = userId
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.accessToken = try container.decode(String.self, forKey: .accessToken)
        if let intExpires = try? container.decodeIfPresent(Int64.self, forKey: .expiresIn) {
            self.expiresIn = intExpires
        } else if let rawExpires = try? container.decodeIfPresent(String.self, forKey: .expiresIn),
                  let parsedExpires = Int64(rawExpires.trimmingCharacters(in: .whitespacesAndNewlines)) {
            self.expiresIn = parsedExpires
        } else {
            self.expiresIn = 0
        }
        self.tokenType = try container.decodeIfPresent(String.self, forKey: .tokenType)
        self.scope = try container.decodeIfPresent(String.self, forKey: .scope)
        self.refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken) ?? ""
        if let strUserId = try? container.decodeIfPresent(String.self, forKey: .userId) {
            self.userId = strUserId
        } else if let intUserId = try? container.decodeIfPresent(Int64.self, forKey: .userId) {
            self.userId = String(intUserId)
        } else {
            self.userId = ""
        }
    }
}

public struct V0PagedDTO<Item: Decodable & Sendable>: Decodable, Sendable {
    public let data: [Item]
    public let total: Int
    public let limit: Int
    public let offset: Int

    public init(data: [Item] = [], total: Int = 0, limit: Int = 0, offset: Int = 0) {
        self.data = data
        self.total = total
        self.limit = limit
        self.offset = offset
    }

    private enum CodingKeys: String, CodingKey {
        case data, total, limit, offset
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.data = try container.decodeIfPresent([Item].self, forKey: .data) ?? []
        self.total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
        self.limit = try container.decodeIfPresent(Int.self, forKey: .limit) ?? 0
        self.offset = try container.decodeIfPresent(Int.self, forKey: .offset) ?? 0
    }
}

public struct P1PagedDTO<Item: Decodable & Sendable>: Decodable, Sendable {
    public let data: [Item]
    public let total: Int

    public init(data: [Item] = [], total: Int = 0) {
        self.data = data
        self.total = total
    }

    private enum CodingKeys: String, CodingKey {
        case data, total
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.data = try container.decodeIfPresent([Item].self, forKey: .data) ?? []
        self.total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
    }
}

/// v0 用户头像三档地址。
public struct V0AvatarDTO: Decodable, Sendable, Equatable {
    public let large: String
    public let medium: String
    public let small: String

    private enum CodingKeys: String, CodingKey {
        case large, medium, small
    }

    public init(large: String = "", medium: String = "", small: String = "") {
        self.large = large
        self.medium = medium
        self.small = small
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.large = try container.decodeIfPresent(String.self, forKey: .large) ?? ""
        self.medium = try container.decodeIfPresent(String.self, forKey: .medium) ?? ""
        self.small = try container.decodeIfPresent(String.self, forKey: .small) ?? ""
    }
}

/// `GET /v0/me` 与 `GET /v0/users/{username}` 返回的 v0 用户基础资料。
public struct MeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let username: String
    public let nickname: String
    public let userGroup: Int
    public let avatar: V0AvatarDTO
    public let sign: String
    public let email: String?
    public let regTime: String?
    public let timeOffset: Int?

    private enum CodingKeys: String, CodingKey {
        case id, username, nickname, avatar, sign, email
        case userGroup = "user_group"
        case regTime = "reg_time"
        case timeOffset = "time_offset"
    }

    public init(
        id: Int,
        username: String,
        nickname: String,
        userGroup: Int = 10,
        avatar: V0AvatarDTO = V0AvatarDTO(),
        sign: String = "",
        email: String? = nil,
        regTime: String? = nil,
        timeOffset: Int? = nil
    ) {
        self.id = id
        self.username = username
        self.nickname = nickname
        self.userGroup = userGroup
        self.avatar = avatar
        self.sign = sign
        self.email = email
        self.regTime = regTime
        self.timeOffset = timeOffset
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        if let strUsername = try? container.decodeIfPresent(String.self, forKey: .username) {
            self.username = strUsername
        } else if let intUsername = try? container.decodeIfPresent(Int64.self, forKey: .username) {
            self.username = String(intUsername)
        } else {
            self.username = String(self.id)
        }
        self.nickname = try container.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        self.userGroup = try container.decodeIfPresent(Int.self, forKey: .userGroup) ?? 10
        self.avatar = try container.decodeIfPresent(V0AvatarDTO.self, forKey: .avatar) ?? V0AvatarDTO()
        self.sign = try container.decodeIfPresent(String.self, forKey: .sign) ?? ""
        self.email = try container.decodeIfPresent(String.self, forKey: .email)
        self.regTime = try container.decodeIfPresent(String.self, forKey: .regTime)
        self.timeOffset = try container.decodeIfPresent(Int.self, forKey: .timeOffset)
    }
}
