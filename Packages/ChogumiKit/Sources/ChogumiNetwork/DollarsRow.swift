import ChogumiModel
import Foundation

/// 旧站 AJAX 响应中 id 与 uid 可能编码为十进制字符串。消息原文默认就是 BBCode。
public struct DollarsRow: Sendable, Decodable {
    public let id: String
    public let uid: Int
    public let nickname: String
    public let avatar: String
    public let timestamp: Int64
    public let message: String
    public let isHTML: Bool

    public var body: String { isHTML ? WebHTMLParser.bbcodeOfHtml(message) : message }

    private enum CodingKeys: String, CodingKey {
        case id, uid, nickname, avatar, timestamp, msg
        case isHTML = "is_html"
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func scalar(_ key: CodingKeys) throws -> String {
            if let value = try? fields.decode(String.self, forKey: key) { return value }
            return String(try fields.decode(Int64.self, forKey: key))
        }
        id = try scalar(.id)
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              // Bangumi娘使用 UID 0。缺失或损坏的 UID 仍是协议错误。
              let uid = Int(try scalar(.uid)), uid >= 0,
              let seconds = Int64(try scalar(.timestamp)), (1...Int64.max / 1000).contains(seconds) else {
            throw Failure.badResponse
        }
        self.uid = uid
        timestamp = seconds
        nickname = try fields.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        avatar = try fields.decodeIfPresent(String.self, forKey: .avatar) ?? ""
        message = try fields.decode(String.self, forKey: .msg)
        if let flag = try? fields.decode(Bool.self, forKey: .isHTML) {
            isHTML = flag
        } else {
            let flag = try? scalar(.isHTML)
            isHTML = flag == "1" || flag == "true"
        }
    }

    static func parse(_ data: Data) throws -> [Self] {
        do {
            return try JSONDecoder().decode([Self]?.self, from: data) ?? []
        } catch {
            throw Failure.badResponse
        }
    }
}
