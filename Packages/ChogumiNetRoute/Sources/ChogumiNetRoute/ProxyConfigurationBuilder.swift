import Foundation
import Network

/// 代理主机所属的网络地址作用域分类（纯离线判定，不触发 DNS 解析）。
public enum NetworkAddressScope: Sendable, Equatable {
    /// 本机回环地址（`localhost`、`127.0.0.0/8`、`::1` 及对应 IPv4 映射 IPv6）。
    case loopback
    /// 局域网或链路本地地址（RFC1918、链路本地、CGNAT、IPv6 ULA / 链路本地、`.local` 及单标签主机名）。
    case localNetwork
    /// 公网 IP 或常规多段外部域名。
    case publicOrRemote
}

/// 离线局域网地址分类器：用于识别代理主机是否可能触发 iOS 局域网权限提示或受限于本地网络策略。
public enum LocalNetworkAddressClassifier {
    public static func classify(_ rawHost: String) -> NetworkAddressScope {
        let normalized = normalize(rawHost)
        guard !normalized.isEmpty else { return .publicOrRemote }

        if normalized == "localhost" || normalized.hasSuffix(".localhost") {
            return .loopback
        }

        if let ipv4 = IPv4Address(normalized) {
            return classifyIPv4Bytes(Array(ipv4.rawValue))
        }

        let withoutZone = stripIPv6Zone(normalized)
        if withoutZone.contains(":"), let ipv6 = IPv6Address(withoutZone) {
            return classifyIPv6Bytes(Array(ipv6.rawValue))
        }

        if normalized.hasSuffix(".local")
            || normalized.hasSuffix(".lan")
            || normalized.hasSuffix(".home.arpa")
            || normalized.hasSuffix(".internal")
            || !normalized.contains(".") {
            return .localNetwork
        }

        return .publicOrRemote
    }

    public static func isLoopback(_ host: String) -> Bool {
        classify(host) == .loopback
    }

    public static func isLocalNetwork(_ host: String) -> Bool {
        classify(host) == .localNetwork
    }

    public static func isLocalOrLoopback(_ host: String) -> Bool {
        let scope = classify(host)
        return scope == .loopback || scope == .localNetwork
    }

    /// 判断连接该主机是否可能触发 iOS 局域网访问权限检查（回环与明确公网 IP 不会触发）。
    public static func mayRequireLocalNetworkPermission(_ host: String) -> Bool {
        let normalized = normalize(host)
        guard !normalized.isEmpty else { return false }
        if normalized == "localhost" || normalized.hasSuffix(".localhost") {
            return false
        }
        if let ipv4 = IPv4Address(normalized) {
            return classifyIPv4Bytes(Array(ipv4.rawValue)) == .localNetwork
        }
        let withoutZone = stripIPv6Zone(normalized)
        if withoutZone.contains(":"), let ipv6 = IPv6Address(withoutZone) {
            return classifyIPv6Bytes(Array(ipv6.rawValue)) == .localNetwork
        }
        // 非字面量主机名（含 `.local`、单标签、或可能解析为内网 IP 的私域主机名）按可能需要局域网权限处理。
        return true
    }

    private static func normalize(_ rawHost: String) -> String {
        var host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }

    private static func stripIPv6Zone(_ host: String) -> String {
        if let percent = host.firstIndex(of: "%") {
            return String(host[..<percent])
        }
        return host
    }

    private static func classifyIPv4Bytes(_ bytes: [UInt8]) -> NetworkAddressScope {
        guard bytes.count == 4 else { return .publicOrRemote }
        let b0 = bytes[0]
        let b1 = bytes[1]

        // 127.0.0.0/8 loopback
        if b0 == 127 {
            return .loopback
        }
        // 10.0.0.0/8 (RFC 1918)
        if b0 == 10 {
            return .localNetwork
        }
        // 172.16.0.0/12 (RFC 1918)
        if b0 == 172 && (16...31).contains(b1) {
            return .localNetwork
        }
        // 192.168.0.0/16 (RFC 1918)
        if b0 == 192 && b1 == 168 {
            return .localNetwork
        }
        // 169.254.0.0/16 (IPv4 link-local)
        if b0 == 169 && b1 == 254 {
            return .localNetwork
        }
        // 100.64.0.0/10 (RFC 6598 CGNAT / Tailscale 等私网段)
        if b0 == 100 && (64...127).contains(b1) {
            return .localNetwork
        }
        // 0.0.0.0/8 unspecified local
        if b0 == 0 {
            return .localNetwork
        }

        return .publicOrRemote
    }

    private static func classifyIPv6Bytes(_ bytes: [UInt8]) -> NetworkAddressScope {
        guard bytes.count == 16 else { return .publicOrRemote }

        // ::1 loopback
        let isLoopback = bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
        if isLoopback {
            return .loopback
        }

        // ::ffff:0:0/96 IPv4-mapped IPv6 -> 按内嵌 IPv4 规则分类
        let isIPv4Mapped = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
        if isIPv4Mapped {
            return classifyIPv4Bytes(Array(bytes[12..<16]))
        }

        // fc00::/7 Unique Local Address
        if (bytes[0] & 0xFE) == 0xFC {
            return .localNetwork
        }

        // fe80::/10 Link-Local Unicast
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 {
            return .localNetwork
        }

        // :: unspecified
        if bytes.allSatisfy({ $0 == 0 }) {
            return .localNetwork
        }

        return .publicOrRemote
    }
}

/// 构造原生 `Network.ProxyConfiguration` 的唯一工厂。
///
/// 严格保持 fail-closed 契约（`allowFailover` 恒为 `false`，绝不静默回落系统网络），
/// 并仅在 `config.authEnabled == true` 且凭据非空时调用 `applyCredential(username:password:)`。
public enum ProxyConfigurationBuilder {
    public static func makeConfiguration(
        for config: ProxyConfig,
        credentials: ProxyCredentials? = nil
    ) -> ProxyConfiguration? {
        let hostString = ProxyDraft.sanitizeHost(config.host)
        guard ProxyDraft.validateHost(hostString),
              (1...65535).contains(config.port),
              let port = NWEndpoint.Port(rawValue: UInt16(config.port)) else {
            return nil
        }

        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(hostString), port: port)
        var configuration: ProxyConfiguration
        switch config.kind {
        case .http:
            configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        case .socks5:
            configuration = ProxyConfiguration(socksv5Proxy: endpoint)
        }

        // 显式锁死 fail-closed：代理不可达时直接报错，绝不静默回落至系统网络。
        configuration.allowFailover = false

        if config.authEnabled, let credentials, credentials.isNonEmpty {
            configuration.applyCredential(
                username: credentials.trimmedUsername,
                password: credentials.password
            )
        }

        return configuration
    }
}
