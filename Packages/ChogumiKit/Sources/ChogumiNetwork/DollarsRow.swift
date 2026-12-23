import ChogumiModel
import Foundation

/// 同时解码原站和组件，解码入口指定来源，避免错误响应被识别为另一种协议。
public struct DollarsRow: Sendable, Decodable {
    public let id: String
    public let uid: Int
    public let nickname: String
    public let avatar: String
    public let timestamp: Int64
    public let message: String
    public let isHTML: Bool
    public let roomID: Int64?
    public let replyTo: Int64?
    public let removed: Bool
    public let reactions: [Int: String]
    public var body: String { isHTML ? WebHTMLParser.bbcodeOfHtml(message) : message }

    private enum Field: String, CodingKey {
        case id, uid, nickname, avatar, timestamp, msg, message, reactions
        case isHTML = "is_html"
        case original = "bangumi_id"
        case room = "db_id"
        case parent = "reply_to_id"
        case removed = "is_deleted"
    }

    private struct Reaction: Decodable {
        let user_id: Int
        let emoji: String
    }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: Field.self)
        func field(_ key: Field) -> String? {
            if let s = try? data.decode(String.self, forKey: key) { return s }
            if let n = try? data.decode(Int64.self, forKey: key) { return String(n) }
            return nil
        }
        func flag(_ key: Field) -> Bool {
            (try? data.decode(Bool.self, forKey: key)) ?? (field(key) == "1" || field(key) == "true")
        }
        let component = data.contains(.original) || data.contains(.room)
        roomID = component ? (field(.room) ?? field(.id)).flatMap(Int64.init) : nil
        guard !component || (roomID ?? 0) > 0,
              let wire = component ? field(.original) ?? roomID.map({ "rd-\($0)" }) : field(.id),
              !wire.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let number = field(.uid).flatMap(Int.init), number >= 0,
              let time = field(.timestamp).flatMap(Int64.init), (1...Int64.max / 1000).contains(time) else { throw Failure.badResponse }
        id = wire
        uid = number
        timestamp = time
        nickname = field(.nickname) ?? ""
        avatar = field(.avatar) ?? ""
        isHTML = flag(.isHTML)
        removed = component && flag(.removed)
        message = removed ? "" : try data.decode(String.self, forKey: component ? .message : .msg)
        replyTo = field(.parent).flatMap(Int64.init)
        let items = (try? data.decode([Reaction].self, forKey: .reactions)) ?? []
        reactions = items.reduce(into: [:]) { result, item in
            if (1...40).contains(item.emoji.count) { result[item.user_id] = item.emoji }
        }
    }

    static func parse(_ data: Data, component: Bool = false) throws -> [Self] {
        do {
            let rows = try JSONDecoder().decode([Self]?.self, from: data)
            guard rows != nil || !component, (rows ?? []).allSatisfy({ ($0.roomID != nil) == component }) else {
                throw Failure.badResponse
            }
            return rows ?? []
        } catch {
            throw Failure.badResponse
        }
    }
}
