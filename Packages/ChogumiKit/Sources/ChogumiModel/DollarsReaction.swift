import Foundation

/// 组件以原码切换贴贴。旧消息里的 Unicode 和非标准写法同样可以查看、取消。
public struct DollarsReaction: Equatable, Sendable {
    public let code: String
    public let nickname: String
    public let avatar: String?

    public init(code: String, nickname: String = "", avatar: String? = nil) {
        self.code = code
        self.nickname = nickname
        self.avatar = avatar
    }

    public var value: Int? { SmileyCatalog.reaction(ofCode: code) }

    public static func wire(for selection: Int?, current: Self?) -> String? {
        guard let selection else { return current?.code }
        return SmileyCatalog.code(ofReaction: selection).map(smileyTextOf)
    }
}
