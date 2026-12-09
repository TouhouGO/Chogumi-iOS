import ChogumiModel
import Foundation

/// 角色与人物在 p1 路径中的资源段。
public enum MonoResource: String, Sendable, Equatable, Hashable {
    case characters
    case persons

    public static func of(_ type: MonoType) -> MonoResource {
        type == .character ? .characters : .persons
    }
}

/// 角色 / 人物 p1 开放接口客户端。
public final class MonoAPI: Sendable {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getCharacter(id: Int, accessToken: String? = nil) async throws -> P1CharacterDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/characters/\(id)"),
                accessToken: accessToken
            )
        )
    }

    public func getPerson(id: Int, accessToken: String? = nil) async throws -> P1PersonDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/persons/\(id)"),
                accessToken: accessToken
            )
        )
    }

    public func getCharacterCasts(
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1CharacterSubjectDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/characters/\(id)/casts"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getPersonWorks(
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1PersonWorkDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/persons/\(id)/works"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getPersonCasts(
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        subjectType: Int? = nil,
        type: Int? = nil,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1PersonCharacterDTO> {
        var queryItems = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let subjectType {
            queryItems.append(URLQueryItem(name: "subjectType", value: String(subjectType)))
        }
        if let type {
            queryItems.append(URLQueryItem(name: "type", value: String(type)))
        }
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/persons/\(id)/casts"),
                queryItems: queryItems,
                accessToken: accessToken
            )
        )
    }

    public func getCharacterRelations(
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1CharacterRelationDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/characters/\(id)/relations"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getPersonRelations(
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1PersonRelationDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/persons/\(id)/relations"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getIndexes(
        resource: MonoResource,
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimIndexDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/\(resource.rawValue)/\(id)/indexes"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getComments(
        resource: MonoResource,
        id: Int,
        accessToken: String? = nil
    ) async throws -> [P1CommentDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/\(resource.rawValue)/\(id)/comments"),
                accessToken: accessToken
            )
        )
    }

    public func setCollected(
        resource: MonoResource,
        id: Int,
        collected: Bool,
        accessToken: String
    ) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: collected ? "PUT" : "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/collections/\(resource.rawValue)/\(id)"),
                accessToken: accessToken
            )
        )
    }
}
