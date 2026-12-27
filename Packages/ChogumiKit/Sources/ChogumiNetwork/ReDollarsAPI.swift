import ChogumiModel
import Foundation
import Synchronization

/// 组件请求沿用全局线路，禁止继承原站 Cookie 或把凭据带入重定向。
public struct ReDollarsAPI: Sendable {
    private let transport: any HTTPTransport
    private let download: (any HTTPFileDownloadTransport)?
    private let service = "https://rd.ry.mk/api/v1"
    private let uploads = "https://up.ry.mk"

    public init(transport: any HTTPTransport, download: (any HTTPFileDownloadTransport)? = nil) {
        self.transport = transport
        self.download = download
    }

    private func request(_ address: String, method: String = "GET", token: String? = nil, body: Data? = nil,
                         type: String = "application/json") async throws -> Data {
        guard let url = URL(string: address) else { throw Failure.badResponse }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: body == nil ? 10 : 45)
        req.httpShouldHandleCookies = false
        req.httpMethod = method
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue(type, forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let (data, response) = try await transport.perform(req, followRedirects: false)
        guard (200...299).contains(response.statusCode) else {
            throw HTTPStatusError(statusCode: response.statusCode, body: data)
        }
        return data
    }

    public func messages(after: Int64?, before: Int64?) async throws -> [DollarsRow] {
        var path = "\(service)/messages?limit=100"
        if let before { path += "&before_id=\(before)" }
        if let after { path += "&since_db_id=\(after)" }
        return try DollarsRow.parse(await request(path), component: true)
    }

    private struct Authentication: Decodable {
        let status: Bool
        let token: String?
        let user: User

        struct User: Decodable {
            let id: Int
            let nickname: String
            private enum Field: CodingKey { case id, nickname }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: Field.self)
                guard let value = (try? fields.decode(Int.self, forKey: .id)) ??
                    (try? fields.decode(String.self, forKey: .id)).flatMap(Int.init) else { throw Failure.badResponse }
                id = value
                nickname = try fields.decodeIfPresent(String.self, forKey: .nickname) ?? ""
            }
        }
    }

    private func verified(_ data: Data, viewer: Int) throws -> Authentication {
        guard viewer > 0, let result = try? JSONDecoder().decode(Authentication.self, from: data),
              result.status, result.user.id == viewer else { throw Failure.badResponse }
        return result
    }

    /// 授权窗口的返回值仅用于换取组件凭据，不作为后续请求的 Bearer。
    public func exchange(_ result: String, viewer: Int) async throws -> String {
        let body = try JSONEncoder().encode(["token": result])
        let data = try await request(service + "/auth/token-login", method: "POST", body: body)
        guard let token = try verified(data, viewer: viewer).token, !token.isEmpty,
              !token.contains(where: \.isWhitespace) else { throw Failure.badResponse }
        return token
    }

    public func authorize(token: String, viewer: Int) async throws -> String {
        let data = try await request(service + "/auth/me", token: token)
        return try verified(data, viewer: viewer).user.nickname
    }

    private struct Receipt: Decodable { let status: Bool }

    private func confirm(_ data: Data) throws {
        guard (try? JSONDecoder().decode(Receipt.self, from: data))?.status == true else { throw Failure.badResponse }
    }

    public func revise(id: Int64, content: String?, token: String) async throws {
        guard id > 0 else { throw Failure.badResponse }
        let url = "\(service)/messages/\(id)"
        if let content {
            let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw Failure.badResponse }
            let body = try JSONEncoder().encode(["content": text])
            try confirm(await request(url, method: "PUT", token: token, body: body))
        } else {
            try confirm(await request(url, method: "DELETE", token: token))
        }
    }

    public func react(id: Int64, emoji: String, token: String, viewer: Int, nickname: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["emoji": emoji, "user_id": viewer, "nickname": nickname])
        try confirm(await request("\(service)/messages/\(id)/reactions", method: "POST", token: token, body: body))
    }

    public func voice(_ url: URL) async throws -> Data {
        guard let download, url.scheme == "https", let host = url.host(),
              ["up.ry.mk", "rd.ry.mk"].contains(host), url.user == nil, url.password == nil,
              url.port == nil else { throw Failure.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        let buffer = Mutex(Data())
        let response = try await download.download(
            request, options: .init(stallTimeoutSeconds: 10, resourceTimeoutSeconds: 45, maxRedirects: 0),
            onResponse: { _, _ in }, onChunk: { chunk in
                try buffer.withLock { data in
                    guard data.count + chunk.count <= 4 * 1024 * 1024 else { throw Failure.badResponse }
                    data.append(chunk)
                }
            }
        )
        let data = buffer.withLock { $0 }
        guard (200...299).contains(response.statusCode), !data.isEmpty else { throw Failure.badResponse }
        return data
    }

    public func upload(_ bytes: Data, audio: Bool, token: String?) async throws -> String {
        let field = audio ? "file" : "image"
        let filename = audio ? "voice.m4a" : "photo.jpg"
        let mime = audio ? "audio/mp4" : "image/jpeg"
        let boundary = UUID().uuidString
        var form = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"\(filename)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8)
        form.append(bytes)
        form.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let auth = !audio && token?.split(separator: ".").count == 3 ? token : nil
        let result = try await request(uploads + "/api/upload" + (audio ? "/file" : ""), method: "POST", token: auth, body: form,
                                       type: "multipart/form-data; boundary=\(boundary)")
        guard let json = try JSONSerialization.jsonObject(with: result) as? [String: Any],
              json["status"] as? Bool != false else { throw Failure.badResponse }
        let nested = json["data"] as? [String: Any]
        let links = (nested?["links"] ?? json["links"]) as? [String: Any]
        let candidates = [json["url"], json["imageUrl"], json["image_url"], json["fileUrl"], nested?["url"], nested?["path"], links?["url"]]
        guard let raw = candidates.compactMap({ $0 as? String }).first else { throw Failure.badResponse }
        let address = raw.hasPrefix("/") ? uploads + raw : raw
        guard address.wholeMatch(of: /https:\/\/[^\s\[\]]+/) != nil else { throw Failure.badResponse }
        let tag = audio ? "audio" : "img"
        return "[\(tag)]\(address)[/\(tag)]"
    }
}
