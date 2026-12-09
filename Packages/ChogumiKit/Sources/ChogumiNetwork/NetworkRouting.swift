import Foundation

/// 定制底层 `URLSessionConfiguration` 的扩展点。
///
/// 开放接口、网页会话与图片缓存共用同一组配置器；后续接入自定义代理（`proxyConfigurations`）
/// 或统一传输策略时只需在此注入，无需修改任何业务调用方。
public protocol NetworkSessionConfiguring: Sendable {
    func configure(_ configuration: URLSessionConfiguration)
}

/// 基于闭包的 `NetworkSessionConfiguring` 适配器。
public struct NetworkSessionCustomizer: NetworkSessionConfiguring {
    private let configureHandler: @Sendable (URLSessionConfiguration) -> Void

    public init(_ configure: @escaping @Sendable (URLSessionConfiguration) -> Void) {
        self.configureHandler = configure
    }

    public func configure(_ configuration: URLSessionConfiguration) {
        configureHandler(configuration)
    }
}

/// 包装底层 `HTTPTransport` 的扩展点。
///
/// 用于在请求发出前与响应返回后介入（如后续接入本机回环直连改写、逐跳跳转跟随或动态线路切换），
/// 对上层客户端与数据仓库完全透明。
public protocol HTTPTransportWrapping: Sendable {
    func wrap(_ transport: any HTTPTransport) -> any HTTPTransport
}

/// 基于闭包的 `HTTPTransportWrapping` 适配器。
public struct HTTPTransportWrapper: HTTPTransportWrapping {
    private let wrapHandler: @Sendable (any HTTPTransport) -> any HTTPTransport

    public init(_ wrap: @escaping @Sendable (any HTTPTransport) -> any HTTPTransport) {
        self.wrapHandler = wrap
    }

    public func wrap(_ transport: any HTTPTransport) -> any HTTPTransport {
        wrapHandler(transport)
    }
}

/// 传输通道的基础连接参数（超时与单域名并发连接上限）。
public struct NetworkTransportConfiguration: Sendable, Equatable {
    public let requestTimeout: TimeInterval
    public let resourceTimeout: TimeInterval
    public let maxConnectionsPerHost: Int

    public init(
        requestTimeout: TimeInterval = NetworkConstants.requestTimeoutSeconds,
        resourceTimeout: TimeInterval = NetworkConstants.resourceTimeoutSeconds,
        maxConnectionsPerHost: Int = NetworkConstants.maxConnectionsPerHost
    ) {
        self.requestTimeout = requestTimeout
        self.resourceTimeout = resourceTimeout
        self.maxConnectionsPerHost = maxConnectionsPerHost
    }
}

/// 统一构建 `HTTPTransport` 的工厂协议：应用装配层借此为开放接口、网页会话与图片缓存产出一致的传输通道。
public protocol NetworkTransportFactory: Sendable {
    func makeTransport(configuration: NetworkTransportConfiguration) -> any HTTPTransport
}

public extension NetworkTransportFactory {
    func makeTransport() -> any HTTPTransport {
        makeTransport(configuration: NetworkTransportConfiguration())
    }

    /// 产出支持流式文件下载的传输实现；若 `makeTransport()` 已遵守 `HTTPFileDownloadTransport` 则直接复用。
    func makeFileDownloadTransport() -> any HTTPFileDownloadTransport {
        if let streaming = makeTransport() as? any HTTPFileDownloadTransport {
            return streaming
        }
        return URLSessionHTTPTransport()
    }
}

/// 默认系统网络传输工厂：基于 `URLSessionHTTPTransport` 构造禁用系统缓存与自动 Cookie 的会话，
/// 并按注册顺序依次应用 `sessionConfigurers` 与 `transportWrappers`。
public struct SystemNetworkTransportFactory: NetworkTransportFactory {
    public let sessionConfigurers: [any NetworkSessionConfiguring]
    public let transportWrappers: [any HTTPTransportWrapping]

    public init(
        sessionConfigurers: [any NetworkSessionConfiguring] = [],
        transportWrappers: [any HTTPTransportWrapping] = []
    ) {
        self.sessionConfigurers = sessionConfigurers
        self.transportWrappers = transportWrappers
    }

    public func makeTransport(configuration: NetworkTransportConfiguration) -> any HTTPTransport {
        let base: any HTTPTransport = URLSessionHTTPTransport(
            configuration: configuration,
            sessionConfigurers: sessionConfigurers
        )
        return transportWrappers.reduce(base) { current, wrapper in
            wrapper.wrap(current)
        }
    }
}
