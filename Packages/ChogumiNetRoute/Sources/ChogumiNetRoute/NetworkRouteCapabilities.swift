import Foundation

/// 编译期与运行时可注入的网络路由能力门控。
///
/// 通过单一构建编译条件（`CHOGUMI_DISABLE_DIRECT_ECH` 或 `CHOGUMI_DISABLE_NETWORK_ROUTING`）
/// 即可切换不同分发渠道的网络能力集合，业务层无需条件分支。
public struct NetworkRouteCapabilities: Sendable, Equatable, Codable {
    public let allowsDirectECH: Bool
    public let allowsProxy: Bool
    public let showsLoginNetworkEntry: Bool

    public var isAnyRouteEnabled: Bool {
        allowsDirectECH || allowsProxy
    }

    public init(
        allowsDirectECH: Bool,
        allowsProxy: Bool,
        showsLoginNetworkEntry: Bool
    ) {
        self.allowsDirectECH = allowsDirectECH
        self.allowsProxy = allowsProxy
        self.showsLoginNetworkEntry = showsLoginNetworkEntry
    }

    public static var buildDefault: NetworkRouteCapabilities {
        #if CHOGUMI_DISABLE_NETWORK_ROUTING
        NetworkRouteCapabilities(
            allowsDirectECH: false,
            allowsProxy: false,
            showsLoginNetworkEntry: false
        )
        #elseif CHOGUMI_DISABLE_DIRECT_ECH
        NetworkRouteCapabilities(
            allowsDirectECH: false,
            allowsProxy: true,
            showsLoginNetworkEntry: true
        )
        #else
        NetworkRouteCapabilities(
            allowsDirectECH: true,
            allowsProxy: true,
            showsLoginNetworkEntry: true
        )
        #endif
    }
}
