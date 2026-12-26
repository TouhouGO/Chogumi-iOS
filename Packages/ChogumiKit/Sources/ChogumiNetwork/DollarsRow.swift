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
    public let edited: Bool
    public let reactions: [Int: DollarsReaction]
    public var body: String {
        if isHTML { return WebHTMLParser.bbcodeOfHtml(message) }
        guard roomID == nil else { return message }
        return WebHTMLParser.unescapeHTMLEntities(message.replacingOccurrences(of: "&nbsp;", with: " "))
    }

    private enum Field: String, CodingKey {
        case id, uid, nickname, avatar, timestamp, msg, message, reactions
        case isHTML = "is_html"
        case original = "bangumi_id"
        case room = "db_id"
        case parent = "reply_to_id"
        case removed = "is_deleted"
        case edited = "edited_at"
    }

    private struct Reaction: Decodable {
        let member: (Int, DollarsReaction)?

        private enum Key: String, CodingKey {
            case userID = "user_id"
            case emoji, nickname, avatar
        }

        init(from decoder: Decoder) throws {
            // 一项贴贴字段损坏不影响同一条消息的其他成员。
            guard let fields = try? decoder.container(keyedBy: Key.self),
                  let uid = (try? fields.decode(Int.self, forKey: .userID)) ??
                    (try? fields.decode(String.self, forKey: .userID)).flatMap(Int.init),
                  uid > 0, let code = try? fields.decode(String.self, forKey: .emoji),
                  (1...40).contains(code.utf16.count) else { member = nil; return }
            let nickname = (try? fields.decode(String.self, forKey: .nickname)) ?? ""
            let path = (try? fields.decode(String.self, forKey: .avatar)) ?? ""
            member = (uid, DollarsReaction(code: code, nickname: nickname, avatar: BgmWeb.dollarsAvatar(path)))
        }
    }

    private struct Envelope: Decodable {
        let messages: [DollarsRow]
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
        let component = data.contains(.original) || data.contains(.room) ||
            (!data.contains(.msg) && (data.contains(.message) || flag(.removed)))
        roomID = component ? (field(.room) ?? field(.id)).flatMap(Int64.init) : nil
        guard !component || (roomID ?? 0) > 0,
              let wire = component ? field(.original).flatMap({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }) ?? roomID.map({ "rd-\($0)" }) : field(.id),
              !wire.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let number = field(.uid).flatMap(Int.init), number >= 0,
              let time = field(.timestamp).flatMap(Int64.init), (1...Int64.max / 1000).contains(time) else { throw Failure.badResponse }
        // 组件采集原站时只保留编号中的 ASCII 数字，前导零属于编号。
        let digits = wire.filter { $0 >= "0" && $0 <= "9" }
        id = component || digits.isEmpty ? wire : digits
        uid = number
        timestamp = time
        nickname = field(.nickname) ?? ""
        avatar = field(.avatar) ?? ""
        isHTML = flag(.isHTML)
        removed = component && flag(.removed)
        edited = component && !removed && field(.edited)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        message = removed ? "" : try data.decode(String.self, forKey: component ? .message : .msg)
        replyTo = field(.parent).flatMap(Int64.init)
        let items = (try? data.decode([Reaction].self, forKey: .reactions)) ?? []
        reactions = removed ? [:] : Dictionary(items.compactMap(\.member), uniquingKeysWith: { _, last in last })
    }

    static func parse(_ data: Data, component: Bool = false) throws -> [Self] {
        do {
            let decoder = JSONDecoder()
            let rows: [Self]?
            if component, let envelope = try? decoder.decode(Envelope.self, from: data) {
                rows = envelope.messages
            } else {
                rows = try decoder.decode([Self]?.self, from: data)
            }
            guard rows != nil || !component, (rows ?? []).allSatisfy({ ($0.roomID != nil) == component }) else {
                throw Failure.badResponse
            }
            return rows ?? []
        } catch {
            throw Failure.badResponse
        }
    }
}
