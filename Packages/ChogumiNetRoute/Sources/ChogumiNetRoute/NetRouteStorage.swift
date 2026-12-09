import ChogumiModel
import Foundation
import Security
import Synchronization

/// 持久化的非敏感网络路由配置快照（设备级，登录前即可读写）。
/// 严禁存放代理用户名与密码；敏感凭据唯一落入 `ProxyCredentialStore`（系统钥匙串）。
public struct NetRoutePersistedConfig: Codable, Sendable, Equatable {
    public var mode: RouteMode
    public var confirmedProxy: ProxyConfig?
    public var draftNonSecret: ProxyDraftNonSecret?
    public var cachedECHConfigBase64: String?

    public init(
        mode: RouteMode = .system,
        confirmedProxy: ProxyConfig? = nil,
        draftNonSecret: ProxyDraftNonSecret? = nil,
        cachedECHConfigBase64: String? = nil
    ) {
        self.mode = mode
        self.confirmedProxy = confirmedProxy
        self.draftNonSecret = draftNonSecret
        self.cachedECHConfigBase64 = cachedECHConfigBase64
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case confirmedProxy
        case draftNonSecret
        case cachedECHConfigBase64
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = (try? container.decodeIfPresent(String.self, forKey: .mode))
            .flatMap(RouteMode.init(rawValue:)) ?? .system
        let decodedProxy = try? container.decodeIfPresent(ProxyConfig.self, forKey: .confirmedProxy)
        self.confirmedProxy = decodedProxy?.isValid == true ? decodedProxy : nil
        self.draftNonSecret = try? container.decodeIfPresent(ProxyDraftNonSecret.self, forKey: .draftNonSecret)
        let rawECH = try? container.decodeIfPresent(String.self, forKey: .cachedECHConfigBase64)
        self.cachedECHConfigBase64 = rawECH.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// 非敏感网络路由配置持久化接口。
public protocol NetRouteConfigStore: Sendable {
    func load() throws -> NetRoutePersistedConfig
    func save(_ config: NetRoutePersistedConfig) throws
    func updateCachedECHConfig(_ echBase64: String?) throws
}

public extension NetRouteConfigStore {
    func updateCachedECHConfig(_ echBase64: String?) throws {
        var current = try load()
        let normalized = echBase64.flatMap { $0.isEmpty ? nil : $0 }
        guard current.cachedECHConfigBase64 != normalized else { return }
        current.cachedECHConfigBase64 = normalized
        try save(current)
    }
}

/// 代理认证凭据安全存储接口（生产唯一落入系统钥匙串，零明文回退）。
public protocol ProxyCredentialStore: Sendable {
    func loadCredentials() throws -> ProxyCredentials?
    func saveCredentials(_ credentials: ProxyCredentials) throws
    func deleteCredentials() throws
}

/// 钥匙串凭据存储错误类型。
public enum ProxyCredentialStoreError: Error, Sendable, Equatable {
    case keychainStatus(OSStatus)
    case corruptedPayload
}

/// 基于 Application Support JSON 文件的设备级非敏感配置存储（原子写、登录前可读、排除云备份）。
public final class FileNetRouteConfigStore: NetRouteConfigStore {
    private let fileURL: URL
    private let lock = Mutex<Void>(())

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() throws -> URL {
        let baseDir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return baseDir
            .appending(path: "ChogumiNetRoute", directoryHint: .isDirectory)
            .appending(path: "netroute_config.json", directoryHint: .notDirectory)
    }

    public func load() throws -> NetRoutePersistedConfig {
        try lock.withLock { _ in
            try loadUnlocked()
        }
    }

    public func save(_ config: NetRoutePersistedConfig) throws {
        try lock.withLock { _ in
            try saveUnlocked(config)
        }
    }

    public func updateCachedECHConfig(_ echBase64: String?) throws {
        try lock.withLock { _ in
            var current = (try? loadUnlocked()) ?? NetRoutePersistedConfig()
            let normalized = echBase64.flatMap { $0.isEmpty ? nil : $0 }
            guard current.cachedECHConfigBase64 != normalized else { return }
            current.cachedECHConfigBase64 = normalized
            try saveUnlocked(current)
        }
    }

    private func loadUnlocked() throws -> NetRoutePersistedConfig {
        let path = fileURL.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else {
            return NetRoutePersistedConfig()
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw Failure.storage
        }
        return (try? JSONDecoder().decode(NetRoutePersistedConfig.self, from: data))
            ?? NetRoutePersistedConfig()
    }

    private func saveUnlocked(_ config: NetRoutePersistedConfig) throws {
        do {
            let fm = FileManager.default
            let parent = fileURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: parent.path(percentEncoded: false)) {
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                var dirValues = URLResourceValues()
                dirValues.isExcludedFromBackup = true
                var mutableParent = parent
                try? mutableParent.setResourceValues(dirValues)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(config)
            var writeOptions: Data.WritingOptions = [.atomic]
            #if os(iOS)
            writeOptions.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try data.write(to: fileURL, options: writeOptions)
            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var mutableFileURL = fileURL
            try? mutableFileURL.setResourceValues(fileValues)
        } catch {
            throw Failure.storage
        }
    }
}

/// 底层系统钥匙串调用抽象，便于生产直连 Security.framework 且在单测中无副作用验证状态分支。
public protocol KeychainSecItemClient: Sendable {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, item: Any?)
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

/// 直连系统 `Security.framework` 的默认钥匙串客户端。
public struct SystemKeychainSecItemClient: KeychainSecItemClient {
    public init() {}

    public func copyMatching(_ query: [String: Any]) -> (status: OSStatus, item: Any?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }

    public func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
    }

    public func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}

/// 基于系统钥匙串的代理凭据存储；强制仅设备首次解锁后可访问且严禁任何明文回退。
public final class KeychainProxyCredentialStore: ProxyCredentialStore {
    public static let defaultService = "io.github.touhougo.chogumi.netroute.proxy"
    public static let defaultAccount = "default"

    private struct StoredPayload: Codable {
        let username: String
        let password: String
    }

    private let service: String
    private let account: String
    private let client: any KeychainSecItemClient

    public init(
        service: String = KeychainProxyCredentialStore.defaultService,
        account: String = KeychainProxyCredentialStore.defaultAccount,
        client: any KeychainSecItemClient = SystemKeychainSecItemClient()
    ) {
        self.service = service
        self.account = account
        self.client = client
    }

    public func loadCredentials() throws -> ProxyCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        let (status, item) = client.copyMatching(query)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw ProxyCredentialStoreError.keychainStatus(status)
        }
        guard let data = item as? Data,
              let payload = try? JSONDecoder().decode(StoredPayload.self, from: data) else {
            throw ProxyCredentialStoreError.corruptedPayload
        }
        return ProxyCredentials(username: payload.username, password: payload.password)
    }

    public func saveCredentials(_ credentials: ProxyCredentials) throws {
        let payload = StoredPayload(username: credentials.username, password: credentials.password)
        let data: Data
        do {
            data = try JSONEncoder().encode(payload)
        } catch {
            throw ProxyCredentialStoreError.corruptedPayload
        }

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]
        let addStatus = client.add(addQuery)
        if addStatus == errSecSuccess {
            return
        }
        if addStatus == errSecDuplicateItem {
            let matchQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
            let updates: [String: Any] = [
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                kSecValueData as String: data,
            ]
            let updateStatus = client.update(matchQuery, attributesToUpdate: updates)
            guard updateStatus == errSecSuccess else {
                throw ProxyCredentialStoreError.keychainStatus(updateStatus)
            }
            return
        }
        throw ProxyCredentialStoreError.keychainStatus(addStatus)
    }

    public func deleteCredentials() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = client.delete(query)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ProxyCredentialStoreError.keychainStatus(status)
        }
    }
}

/// 供确定性单元测试使用的内存配置存储。
public final class InMemoryNetRouteConfigStore: NetRouteConfigStore {
    private struct State: Sendable {
        var config: NetRoutePersistedConfig
        var loadError: (any Error)?
        var saveError: (any Error)?
        var saveCount: Int = 0
    }

    private let state: Mutex<State>

    public init(initial: NetRoutePersistedConfig = NetRoutePersistedConfig()) {
        self.state = Mutex(State(config: initial, loadError: nil, saveError: nil))
    }

    public var currentConfig: NetRoutePersistedConfig {
        state.withLock { $0.config }
    }

    public var saveCount: Int {
        state.withLock { $0.saveCount }
    }

    public func setErrors(loadError: (any Error)? = nil, saveError: (any Error)? = nil) {
        state.withLock {
            $0.loadError = loadError
            $0.saveError = saveError
        }
    }

    public func load() throws -> NetRoutePersistedConfig {
        try state.withLock {
            if let error = $0.loadError { throw error }
            return $0.config
        }
    }

    public func save(_ config: NetRoutePersistedConfig) throws {
        try state.withLock {
            if let error = $0.saveError { throw error }
            $0.config = config
            $0.saveCount += 1
        }
    }

    public func updateCachedECHConfig(_ echBase64: String?) throws {
        try state.withLock {
            if let error = $0.saveError { throw error }
            let normalized = echBase64.flatMap { $0.isEmpty ? nil : $0 }
            guard $0.config.cachedECHConfigBase64 != normalized else { return }
            $0.config.cachedECHConfigBase64 = normalized
            $0.saveCount += 1
        }
    }
}

/// 供确定性单元测试使用的内存代理凭据存储。
public final class InMemoryProxyCredentialStore: ProxyCredentialStore {
    private struct State: Sendable {
        var credentials: ProxyCredentials?
        var loadError: (any Error)?
        var saveError: (any Error)?
        var deleteError: (any Error)?
        var saveCount: Int = 0
        var deleteCount: Int = 0
    }

    private let state: Mutex<State>

    public init(initial: ProxyCredentials? = nil) {
        self.state = Mutex(State(credentials: initial, loadError: nil, saveError: nil, deleteError: nil))
    }

    public var storedCredentials: ProxyCredentials? {
        state.withLock { $0.credentials }
    }

    public var saveCount: Int {
        state.withLock { $0.saveCount }
    }

    public var deleteCount: Int {
        state.withLock { $0.deleteCount }
    }

    public func setErrors(
        loadError: (any Error)? = nil,
        saveError: (any Error)? = nil,
        deleteError: (any Error)? = nil
    ) {
        state.withLock {
            $0.loadError = loadError
            $0.saveError = saveError
            $0.deleteError = deleteError
        }
    }

    public func loadCredentials() throws -> ProxyCredentials? {
        try state.withLock {
            if let error = $0.loadError { throw error }
            return $0.credentials
        }
    }

    public func saveCredentials(_ credentials: ProxyCredentials) throws {
        try state.withLock {
            if let error = $0.saveError { throw error }
            $0.credentials = credentials
            $0.saveCount += 1
        }
    }

    public func deleteCredentials() throws {
        try state.withLock {
            if let error = $0.deleteError { throw error }
            $0.credentials = nil
            $0.deleteCount += 1
        }
    }
}
