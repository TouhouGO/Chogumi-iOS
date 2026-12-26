import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Network
import WebKit

/// 在单一接入点定制 `WKWebsiteDataStore`（例如网络线路模块写入 `WKWebsiteDataStore.proxyConfigurations`）的扩展槽。
typealias WebViewDataStoreCustomizer = @MainActor @Sendable (WKWebsiteDataStore) -> Void

/// 原生 iOS 26 `WebKit`（`WebPage` / `WKWebsiteDataStore`）会话桥接器。
///
/// 默认使用 `.nonPersistent()` 数据存储与固定 `NetworkConstants.webUserAgent`，
/// 并在 `makeDataStore()` 与运行期热更新中同步应用内 `ProxyConfiguration` 与扩展槽，
/// 同时提供 `bgm.tv` Cookie 头提取与账号离开时的网页存储清理能力。
@MainActor
final class WebSessionBridge {
    private let usePersistentDataStore: Bool
    private let dataStoreCustomizers: [WebViewDataStoreCustomizer]
    private var currentProxyConfiguration: ProxyConfiguration?
    private var activeDataStore: WKWebsiteDataStore?
    private let liveDataStores = NSHashTable<WKWebsiteDataStore>.weakObjects()

    init(
        usePersistentDataStore: Bool = false,
        initialProxyConfiguration: ProxyConfiguration? = nil,
        dataStoreCustomizers: [WebViewDataStoreCustomizer] = []
    ) {
        self.usePersistentDataStore = usePersistentDataStore
        self.currentProxyConfiguration = initialProxyConfiguration
        self.dataStoreCustomizers = dataStoreCustomizers
    }

    /// 创建并按当前应用内代理配置与扩展槽初始化 `WKWebsiteDataStore`（默认非持久化）。
    func makeDataStore() -> WKWebsiteDataStore {
        let store: WKWebsiteDataStore = usePersistentDataStore ? .default() : .nonPersistent()
        store.proxyConfigurations = currentProxyConfiguration.map { [$0] } ?? []
        for customizer in dataStoreCustomizers {
            customizer(store)
        }
        liveDataStores.add(store)
        return store
    }

    /// 第三方组件使用全新的临时存储，只继承网络线路，不继承应用登录会话或 Cookie 定制。
    func makeIsolatedDataStore() -> WKWebsiteDataStore {
        let store = WKWebsiteDataStore.nonPersistent()
        store.proxyConfigurations = currentProxyConfiguration.map { [$0] } ?? []
        liveDataStores.add(store)
        return store
    }

    /// 实时同步应用内代理配置至活跃的 `WKWebsiteDataStore`（覆盖站内 Turnstile 与网页登录视图）。
    func updateProxyConfiguration(_ configuration: ProxyConfiguration?) {
        currentProxyConfiguration = configuration
        let configurations = configuration.map { [$0] } ?? []
        activeDataStore?.proxyConfigurations = configurations
        for store in liveDataStores.allObjects {
            store.proxyConfigurations = configurations
        }
    }

    /// 构造 `WebPage.Configuration`：复用当前会话数据存储（或显式传入的数据存储）并启用脚本与子资源加载。
    func makeConfiguration(dataStore: WKWebsiteDataStore? = nil) -> WebPage.Configuration {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = dataStore ?? currentDataStore()
        configuration.loadsSubresources = true
        configuration.defaultNavigationPreferences.allowsContentJavaScript = true
        return configuration
    }

    /// 创建原生 iOS 26 `WebPage` 并固定设置 `NetworkConstants.webUserAgent`。
    func makePage(configuration: WebPage.Configuration? = nil) -> WebPage {
        let page = WebPage(configuration: configuration ?? makeConfiguration())
        page.customUserAgent = NetworkConstants.webUserAgent
        return page
    }

    /// 创建带自定义导航决策器的原生 iOS 26 `WebPage` 并固定设置 `NetworkConstants.webUserAgent`。
    func makePage(
        configuration: WebPage.Configuration? = nil,
        navigationDecider: some WebPage.NavigationDeciding
    ) -> WebPage {
        let page = WebPage(
            configuration: configuration ?? makeConfiguration(),
            navigationDecider: navigationDecider
        )
        page.customUserAgent = NetworkConstants.webUserAgent
        return page
    }

    /// 从指定或当前桥接 `WKWebsiteDataStore` 提取适用于 `https://bgm.tv` 的 `Cookie` 请求头值。
    func extractBgmCookieHeader(from dataStore: WKWebsiteDataStore? = nil) async -> String? {
        guard let targetStore = dataStore ?? activeDataStore else { return nil }
        let cookies = await targetStore.httpCookieStore.allCookies()
        return Self.extractBgmCookieHeader(from: cookies)
    }

    /// 纯函数筛选适用于 `https://bgm.tv` 根路径且未过期的 Cookie，拼装为标准 `Cookie` 请求头值。
    nonisolated static func extractBgmCookieHeader(
        from cookies: [HTTPCookie],
        now: Date = Date()
    ) -> String? {
        guard let targetHost = BangumiSite.webBaseURL.host?.lowercased() else {
            return nil
        }

        var selected: [String: (value: String, isHostOnly: Bool)] = [:]
        var order: [String] = []

        for cookie in cookies {
            if let expiresDate = cookie.expiresDate, expiresDate <= now {
                continue
            }
            guard matchesBgmHost(cookie.domain, targetHost: targetHost) else {
                continue
            }
            guard cookie.path.isEmpty || cookie.path == "/" else {
                continue
            }

            let name = cookie.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = cookie.value
            let loweredValue = value.lowercased()
            guard !name.isEmpty,
                  !value.isEmpty,
                  loweredValue != "delete",
                  loweredValue != "deleted" else {
                continue
            }

            let isHostOnly = !cookie.domain.hasPrefix(".")
            if let existing = selected[name] {
                if isHostOnly || !existing.isHostOnly {
                    selected[name] = (value: value, isHostOnly: isHostOnly)
                }
            } else {
                order.append(name)
                selected[name] = (value: value, isHostOnly: isHostOnly)
            }
        }

        guard !order.isEmpty else { return nil }
        return order.compactMap { name in
            selected[name].map { "\(name)=\($0.value)" }
        }.joined(separator: "; ")
    }

    /// 账号离开（登出或直接换号）时清空网页存储与 Cookie，并重置会话数据存储避免验证态跨账号串联。
    func resetWebViewData(additionalStores: [WKWebsiteDataStore] = []) async {
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        var stores: [WKWebsiteDataStore] = []
        if let activeDataStore {
            stores.append(activeDataStore)
            self.activeDataStore = nil
        }
        stores.append(contentsOf: additionalStores)
        stores.append(.default())

        var seen = Set<ObjectIdentifier>()
        for store in stores where seen.insert(ObjectIdentifier(store)).inserted {
            await store.removeData(ofTypes: allTypes, modifiedSince: .distantPast)
        }
    }

    /// 监听账号会话流：仅在已登录账号登出或直接切换为另一账号时触发 `resetWebViewData()`。
    func observeAccountDepartures(from authRepository: AuthRepository) async {
        var activeUserId: Int?
        for await state in await authRepository.sessionStates() {
            let nextUserId: Int?
            switch state {
            case .authenticated(let account):
                nextUserId = account.userId
            case .unauthenticated:
                nextUserId = nil
            case .initializing, .initializationError:
                continue
            }

            let departedUserId = activeUserId
            activeUserId = nextUserId
            if departedUserId != nil, departedUserId != nextUserId {
                await resetWebViewData()
            }
        }
    }

    // MARK: - Private

    private func currentDataStore() -> WKWebsiteDataStore {
        if let activeDataStore {
            return activeDataStore
        }
        let store = makeDataStore()
        activeDataStore = store
        return store
    }

    private nonisolated static func matchesBgmHost(_ rawDomain: String, targetHost: String) -> Bool {
        let domain = rawDomain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !domain.isEmpty else { return false }
        let normalized = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return normalized == targetHost
    }
}
