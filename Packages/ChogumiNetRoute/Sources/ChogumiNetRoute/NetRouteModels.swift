import Foundation
import Network

/// 应用级网络线路模式；直连与代理互斥，均关闭时为系统网络。
public enum RouteMode: String, Codable, Sendable, Equatable, CaseIterable {
    case system
    case direct
    case proxy
}

/// 应用内代理协议类型；HTTP（CONNECT 隧道）与 SOCKS5 均由代理端解析目标域名。
public enum ProxyKind: String, Codable, Sendable, Equatable, CaseIterable {
    case http
    case socks5

    public var displayLabel: String {
        switch self {
        case .http: "HTTP"
        case .socks5: "SOCKS5"
        }
    }
}

/// 非敏感代理配置（不含账号密码；可持久化到应用配置 JSON）。
public struct ProxyConfig: Codable, Sendable, Equatable {
    public let kind: ProxyKind
    public let host: String
    public let port: Int
    public let authEnabled: Bool

    public init(
        kind: ProxyKind = .socks5,
        host: String,
        port: Int,
        authEnabled: Bool = false
    ) {
        self.kind = kind
        self.host = host
        self.port = port
        self.authEnabled = authEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case host
        case port
        case authEnabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawKind = try container.decode(String.self, forKey: .kind)
        guard let kind = ProxyKind(rawValue: rawKind) else {
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unknown ProxyKind"
            )
        }
        let host = try container.decode(String.self, forKey: .host)
        let port = try container.decode(Int.self, forKey: .port)
        let authEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .authEnabled)) ?? false
        self.kind = kind
        self.host = host
        self.port = port
        self.authEnabled = authEnabled
    }

    public var isValid: Bool {
        ProxyDraft.validateHost(host) && (1...65535).contains(port)
    }
}

/// 代理认证凭据；仅存放于系统钥匙串，严禁写入日志、UserDefaults 或明文 JSON。
public struct ProxyCredentials: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public var username: String
    public var password: String

    public init(username: String = "", password: String = "") {
        self.username = username
        self.password = password
    }

    public var trimmedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isNonEmpty: Bool {
        !trimmedUsername.isEmpty && !password.isEmpty
    }

    public var description: String {
        "ProxyCredentials(redacted)"
    }

    public var debugDescription: String {
        "ProxyCredentials(redacted)"
    }
}

/// 仅含非敏感字段的代理草稿快照，用于持久化未生效表单输入。
public struct ProxyDraftNonSecret: Codable, Sendable, Equatable {
    public var kind: ProxyKind
    public var host: String
    public var portText: String
    public var authEnabled: Bool

    public init(
        kind: ProxyKind = .socks5,
        host: String = "",
        portText: String = "",
        authEnabled: Bool = false
    ) {
        self.kind = kind
        self.host = ProxyDraft.sanitizeHost(host)
        self.portText = ProxyDraft.sanitizePortText(portText)
        self.authEnabled = authEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case host
        case portText
        case authEnabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = (try? container.decodeIfPresent(String.self, forKey: .kind))
            .flatMap(ProxyKind.init(rawValue:)) ?? .socks5
        let rawHost = (try? container.decodeIfPresent(String.self, forKey: .host)) ?? ""
        let rawPortText = (try? container.decodeIfPresent(String.self, forKey: .portText)) ?? ""
        self.host = ProxyDraft.sanitizeHost(rawHost)
        self.portText = ProxyDraft.sanitizePortText(rawPortText)
        self.authEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .authEnabled)) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(ProxyDraft.sanitizeHost(host), forKey: .host)
        try container.encode(ProxyDraft.sanitizePortText(portText), forKey: .portText)
        try container.encode(authEnabled, forKey: .authEnabled)
    }
}

/// 代理草稿校验错误类型。
public enum ProxyDraftValidationError: Sendable, Equatable {
    case emptyHost
    case invalidHost
    case emptyPort
    case invalidPort
    case missingCredentials
}

/// 代理草稿校验结果。
public enum ProxyDraftValidation: Sendable, Equatable {
    case valid(ProxyConfig, ProxyCredentials?)
    case invalid(ProxyDraftValidationError)

    public var config: ProxyConfig? {
        if case .valid(let config, _) = self {
            return config
        }
        return nil
    }

    public var credentials: ProxyCredentials? {
        if case .valid(_, let credentials) = self {
            return credentials
        }
        return nil
    }

    public var isValid: Bool {
        if case .valid = self {
            return true
        }
        return false
    }
}

/// 代理设置页表单草稿（连接成功前不影响在途流量）。
public struct ProxyDraft: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public var kind: ProxyKind
    public var host: String
    public var portText: String
    public var authEnabled: Bool
    public var username: String
    public var password: String

    public init(
        kind: ProxyKind = .socks5,
        host: String = "",
        portText: String = "",
        authEnabled: Bool = false,
        username: String = "",
        password: String = ""
    ) {
        self.kind = kind
        self.host = host
        self.portText = portText
        self.authEnabled = authEnabled
        self.username = username
        self.password = password
    }

    public init(config: ProxyConfig, credentials: ProxyCredentials? = nil) {
        self.kind = config.kind
        self.host = config.host
        self.portText = String(config.port)
        self.authEnabled = config.authEnabled
        self.username = config.authEnabled ? (credentials?.username ?? "") : ""
        self.password = config.authEnabled ? (credentials?.password ?? "") : ""
    }

    public init(nonSecret: ProxyDraftNonSecret, credentials: ProxyCredentials? = nil) {
        self.kind = nonSecret.kind
        self.host = nonSecret.host
        self.portText = nonSecret.portText
        self.authEnabled = nonSecret.authEnabled
        self.username = nonSecret.authEnabled ? (credentials?.username ?? "") : ""
        self.password = nonSecret.authEnabled ? (credentials?.password ?? "") : ""
    }

    public var nonSecretSnapshot: ProxyDraftNonSecret {
        ProxyDraftNonSecret(
            kind: kind,
            host: Self.sanitizeHost(host),
            portText: Self.sanitizePortText(portText),
            authEnabled: authEnabled
        )
    }

    public var description: String {
        "ProxyDraft(kind: \(kind.rawValue), host: \(Self.sanitizeHost(host)), portText: \(Self.sanitizePortText(portText)), authEnabled: \(authEnabled), credentials: redacted)"
    }

    public var debugDescription: String {
        description
    }

    /// 清洗用户输入或粘贴的主机地址：去除空白、协议前缀（`http://`、`https://`、`socks5://`、`socks5h://` 等）、
    /// 内嵌凭据（`user:pass@`）、路径、查询串、片段、尾部端口以及 IPv6 方括号。
    public static func sanitizeHost(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }

        if let schemeRange = value.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) {
            value.removeSubrange(schemeRange)
        }

        // 先按空白、路径、查询、片段截断出 authority 段，避免路径中的 `@` 干扰凭据剥离。
        if let separatorIdx = value.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" || $0.isWhitespace }) {
            value = String(value[..<separatorIdx])
        }

        if let atIndex = value.lastIndex(of: "@") {
            value = String(value[value.index(after: atIndex)...])
        }

        if value.hasPrefix("[") {
            if let closeBracket = value.firstIndex(of: "]") {
                value = String(value[value.index(after: value.startIndex)..<closeBracket])
            } else {
                value = String(value.dropFirst())
            }
        } else {
            let colonCount = value.reduce(into: 0) { count, ch in
                if ch == ":" { count += 1 }
            }
            if colonCount == 1, let colonIdx = value.firstIndex(of: ":") {
                value = String(value[..<colonIdx])
            }
        }

        let filtered = value.unicodeScalars.filter { scalar in
            guard scalar.isASCII else { return false }
            switch scalar.value {
            case 48...57, 65...90, 97...122, 45, 46, 58:
                // 0-9, A-Z, a-z, '-', '.', ':'
                return true
            default:
                return false
            }
        }
        return String(String.UnicodeScalarView(filtered))
    }

    /// 清洗端口输入：仅保留 ASCII 数字，最多 5 位。
    public static func sanitizePortText(_ raw: String) -> String {
        let digits = raw.unicodeScalars.filter { $0.value >= 48 && $0.value <= 57 }
        return String(String.UnicodeScalarView(digits).prefix(5))
    }

    /// 严格校验已清洗的主机是否为合法 IPv4、IPv6 或域名。
    public static func validateHost(_ rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, host.count <= 253 else { return false }

        if host.contains(":") {
            return IPv6Address(host) != nil
        }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty else { return false }

        let allDigitsOnly = labels.allSatisfy { label in
            !label.isEmpty && label.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
        }
        if allDigitsOnly {
            return labels.count == 4 && IPv4Address(host) != nil
        }

        for label in labels {
            guard !label.isEmpty, label.count <= 63 else { return false }
            guard let first = label.unicodeScalars.first, let last = label.unicodeScalars.last else {
                return false
            }
            guard isASCIIAlphaNumeric(first), isASCIIAlphaNumeric(last) else {
                return false
            }
            for scalar in label.unicodeScalars {
                guard isASCIIAlphaNumeric(scalar) || scalar.value == 45 else {
                    return false
                }
            }
        }

        // 多段域名的顶级标签不能为纯数字。
        if labels.count > 1, let lastLabel = labels.last {
            let tldAllDigits = lastLabel.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
            if tldAllDigits {
                return false
            }
        }

        return true
    }

    /// 按严格规则校验当前草稿并产出非敏感 `ProxyConfig` 与可选 `ProxyCredentials`。
    public func validatedConfig() -> ProxyDraftValidation {
        let sanitizedHost = Self.sanitizeHost(host)
        if sanitizedHost.isEmpty {
            return .invalid(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .emptyHost : .invalidHost)
        }
        guard Self.validateHost(sanitizedHost) else {
            return .invalid(.invalidHost)
        }

        let trimmedPort = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPort.isEmpty else {
            return .invalid(.emptyPort)
        }
        guard trimmedPort.count <= 5,
              trimmedPort.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }),
              let port = Int(trimmedPort),
              (1...65535).contains(port) else {
            return .invalid(.invalidPort)
        }

        if authEnabled {
            let credentials = ProxyCredentials(
                username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            guard credentials.isNonEmpty else {
                return .invalid(.missingCredentials)
            }
            return .valid(
                ProxyConfig(kind: kind, host: sanitizedHost, port: port, authEnabled: true),
                credentials
            )
        }

        return .valid(
            ProxyConfig(kind: kind, host: sanitizedHost, port: port, authEnabled: false),
            nil
        )
    }

    private static func isASCIIAlphaNumeric(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 48...57, 65...90, 97...122:
            true
        default:
            false
        }
    }
}

/// 代理配置区的状态行语义。
public enum ProxyStatus: Sendable, Equatable {
    case fillIn
    case connecting
    case connected
    case changed
    case unreachable(String)
    case noLocalNetwork
}

/// 直连（ECH）核心的运行态。
public enum DirectRuntimeState: Sendable, Equatable {
    case idle
    case starting
    case active
    case failed(String)
}

/// 连接诊断探测的四个 Bangumi 核心站点，端点均经线上实测验证为公开只读、直达真实服务且健康时稳定返回 200：
/// - `main`：`HEAD /` 命中主站动态页面，验证旧站与 Cloudflare 边缘状态；
/// - `api`：`GET /v0/episodes?subject_id=1&limit=1`（需应用 `User-Agent`），绕过根路径假 200 与边缘缓存直达 v0 网关；
/// - `next`：`GET /p1/channels/2/tags?limit=1`，绕过根路径静态 SPA 页直达 p1 后端；
/// - `image`：`HEAD /pic/user/l/icon.jpg`（`lain.bgm.tv/` 根路径返回 404，默认头像资产稳定 200），验证图床 CDN 可达性。
public enum HostProbeTarget: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case main
    case api
    case next
    case image

    public var id: String { rawValue }

    public var host: String {
        switch self {
        case .main: "bgm.tv"
        case .api: "api.bgm.tv"
        case .next: "next.bgm.tv"
        case .image: "lain.bgm.tv"
        }
    }

    public var probeMethod: String {
        switch self {
        case .main, .image: "HEAD"
        case .api, .next: "GET"
        }
    }

    public var probePath: String {
        switch self {
        case .main: "/"
        case .api: "/v0/episodes?subject_id=1&limit=1"
        case .next: "/p1/channels/2/tags?limit=1"
        case .image: "/pic/user/l/icon.jpg"
        }
    }

    public var displayTitle: String {
        switch self {
        case .main: "网页"
        case .api: "接口"
        case .next: "新接口"
        case .image: "图片"
        }
    }

    public var probeURL: URL {
        URL(string: "https://\(host)\(probePath)")!
    }
}

/// 网络路由只读状态快照，供设置页与状态摘要统一派生。
public struct NetRouteSnapshot: Sendable, Equatable {
    public let mode: RouteMode
    public let directState: DirectRuntimeState
    public let proxyStatus: ProxyStatus
    public let confirmedProxy: ProxyConfig?
    public let isProxyRouteActive: Bool
    public let draft: ProxyDraft
    public let capabilities: NetworkRouteCapabilities

    public init(
        mode: RouteMode,
        directState: DirectRuntimeState,
        proxyStatus: ProxyStatus,
        confirmedProxy: ProxyConfig?,
        isProxyRouteActive: Bool,
        draft: ProxyDraft,
        capabilities: NetworkRouteCapabilities
    ) {
        self.mode = mode
        self.directState = directState
        self.proxyStatus = proxyStatus
        self.confirmedProxy = confirmedProxy
        self.isProxyRouteActive = isProxyRouteActive
        self.draft = draft
        self.capabilities = capabilities
    }

    /// 当前真实承载请求的生效线路模式（代理开关开启但尚未试连激活前仍走系统网络）。
    public var effectiveRouteMode: RouteMode {
        switch mode {
        case .system:
            .system
        case .direct:
            .direct
        case .proxy:
            isProxyRouteActive ? .proxy : .system
        }
    }

    public var routeSummaryTitle: String {
        switch mode {
        case .system:
            return "系统网络"
        case .direct:
            return "直连"
        case .proxy:
            guard isProxyRouteActive, let confirmed = confirmedProxy else {
                return "系统网络"
            }
            return "\(confirmed.kind.displayLabel) 代理"
        }
    }
}
