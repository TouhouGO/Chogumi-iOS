@testable import ChogumiNetRoute
import Foundation
import Security
import Synchronization
import XCTest

private final class MockKeychainSecItemClient: KeychainSecItemClient {
    struct State {
        var storage: [String: (data: Data, accessible: String)] = [:]
        var nextAddStatus: OSStatus?
        var nextCopyStatus: OSStatus?
        var nextUpdateStatus: OSStatus?
        var nextDeleteStatus: OSStatus?
        var addCalls = 0
        var updateCalls = 0
        var deleteCalls = 0
    }

    let state = Mutex<State>(State())

    private func compositeKey(_ query: [String: Any]) -> String {
        let service = query[kSecAttrService as String] as? String ?? ""
        let account = query[kSecAttrAccount as String] as? String ?? ""
        return "\(service)::\(account)"
    }

    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, item: Any?) {
        state.withLock { current in
            if let forced = current.nextCopyStatus {
                current.nextCopyStatus = nil
                return (forced, nil)
            }
            let key = compositeKey(query)
            guard let stored = current.storage[key] else {
                return (errSecItemNotFound, nil)
            }
            return (errSecSuccess, stored.data)
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        state.withLock { current in
            current.addCalls += 1
            if let forced = current.nextAddStatus {
                current.nextAddStatus = nil
                return forced
            }
            let key = compositeKey(attributes)
            if current.storage[key] != nil {
                return errSecDuplicateItem
            }
            let data = attributes[kSecValueData as String] as? Data ?? Data()
            let accessible = attributes[kSecAttrAccessible as String] as? String ?? ""
            current.storage[key] = (data, accessible)
            return errSecSuccess
        }
    }

    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        state.withLock { current in
            current.updateCalls += 1
            if let forced = current.nextUpdateStatus {
                current.nextUpdateStatus = nil
                return forced
            }
            let key = compositeKey(query)
            guard var existing = current.storage[key] else {
                return errSecItemNotFound
            }
            if let data = attributesToUpdate[kSecValueData as String] as? Data {
                existing.data = data
            }
            if let accessible = attributesToUpdate[kSecAttrAccessible as String] as? String {
                existing.accessible = accessible
            }
            current.storage[key] = existing
            return errSecSuccess
        }
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        state.withLock { current in
            current.deleteCalls += 1
            if let forced = current.nextDeleteStatus {
                current.nextDeleteStatus = nil
                return forced
            }
            let key = compositeKey(query)
            if current.storage.removeValue(forKey: key) != nil {
                return errSecSuccess
            }
            return errSecItemNotFound
        }
    }
}

final class NetRouteStorageAndProxyBuilderTests: XCTestCase {
    func testFileNetRouteConfigStoreRoundTripsAndNeverStoresSecrets() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChogumiNetRouteTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("netroute_config.json")
        let store = FileNetRouteConfigStore(fileURL: fileURL)

        XCTAssertEqual(try store.load(), NetRoutePersistedConfig())

        let config = NetRoutePersistedConfig(
            mode: .proxy,
            confirmedProxy: ProxyConfig(kind: .socks5, host: "192.168.1.5", port: 1080, authEnabled: true),
            draftNonSecret: ProxyDraftNonSecret(kind: .socks5, host: "192.168.1.5", portText: "1080", authEnabled: true),
            cachedECHConfigBase64: "AQIDBA=="
        )
        try store.save(config)
        XCTAssertEqual(try store.load(), config)

        let rawJSON = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertFalse(rawJSON.contains("username"))
        XCTAssertFalse(rawJSON.contains("password"))

        try store.updateCachedECHConfig("BQYHCA==")
        let updated = try store.load()
        XCTAssertEqual(updated.mode, .proxy)
        XCTAssertEqual(updated.confirmedProxy, config.confirmedProxy)
        XCTAssertEqual(updated.cachedECHConfigBase64, "BQYHCA==")

        // 损坏的 JSON 降级为默认配置而不崩溃。
        try Data("not-valid-json".utf8).write(to: fileURL)
        XCTAssertEqual(try store.load(), NetRoutePersistedConfig())
    }

    func testKeychainProxyCredentialStoreUsesDeviceOnlyAccessibilityAndZeroPlaintextFallback() throws {
        let mockClient = MockKeychainSecItemClient()
        let store = KeychainProxyCredentialStore(client: mockClient)

        XCTAssertNil(try store.loadCredentials())

        let creds1 = ProxyCredentials(username: "alice", password: "password-1")
        try store.saveCredentials(creds1)
        XCTAssertEqual(try store.loadCredentials(), creds1)

        let storedAccessibility = mockClient.state.withLock {
            $0.storage["\(KeychainProxyCredentialStore.defaultService)::\(KeychainProxyCredentialStore.defaultAccount)"]?.accessible
        }
        XCTAssertEqual(storedAccessibility, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)

        // 再次写入触发 errSecDuplicateItem -> SecItemUpdate。
        let creds2 = ProxyCredentials(username: "bob", password: "password-2")
        try store.saveCredentials(creds2)
        XCTAssertEqual(try store.loadCredentials(), creds2)
        XCTAssertEqual(mockClient.state.withLock { $0.updateCalls }, 1)

        // 钥匙串报错必须直接抛错，严禁静默明文回退。
        mockClient.state.withLock { $0.nextAddStatus = errSecMissingEntitlement }
        XCTAssertThrowsError(try store.saveCredentials(creds1)) { error in
            XCTAssertEqual(error as? ProxyCredentialStoreError, .keychainStatus(errSecMissingEntitlement))
        }

        try store.deleteCredentials()
        XCTAssertNil(try store.loadCredentials())
        // 再次删除 errSecItemNotFound 视为幂等成功。
        XCTAssertNoThrow(try store.deleteCredentials())
    }

    func testProxyConfigurationBuilderBuildsFailClosedHTTPAndSOCKS5Configurations() {
        let httpConfig = ProxyConfig(kind: .http, host: "127.0.0.1", port: 7890, authEnabled: false)
        let builtHTTP = ProxyConfigurationBuilder.makeConfiguration(for: httpConfig)
        XCTAssertNotNil(builtHTTP)
        XCTAssertEqual(builtHTTP?.allowFailover, false)

        let socksConfig = ProxyConfig(kind: .socks5, host: "192.168.1.5", port: 1080, authEnabled: true)
        let builtSOCKS = ProxyConfigurationBuilder.makeConfiguration(
            for: socksConfig,
            credentials: ProxyCredentials(username: "user", password: "pass")
        )
        XCTAssertNotNil(builtSOCKS)
        XCTAssertEqual(builtSOCKS?.allowFailover, false)

        let ipv6Config = ProxyConfig(kind: .socks5, host: "::1", port: 1080, authEnabled: false)
        let builtIPv6 = ProxyConfigurationBuilder.makeConfiguration(for: ipv6Config)
        XCTAssertNotNil(builtIPv6)
        XCTAssertEqual(builtIPv6?.allowFailover, false)

        XCTAssertNil(ProxyConfigurationBuilder.makeConfiguration(for: ProxyConfig(host: "", port: 1080)))
        XCTAssertNil(ProxyConfigurationBuilder.makeConfiguration(for: ProxyConfig(host: "127.0.0.1", port: 0)))
        XCTAssertNil(ProxyConfigurationBuilder.makeConfiguration(for: ProxyConfig(host: "127.0.0.1", port: 65536)))
    }

    func testLocalNetworkAddressClassifierAccuratelyClassifiesLoopbackLANAndPublicHosts() {
        let loopbackHosts = [
            "localhost",
            "LOCALHOST",
            "127.0.0.1",
            "127.8.8.8",
            "::1",
            "[::1]",
            "0:0:0:0:0:0:0:1",
            "::ffff:127.0.0.1",
        ]
        for host in loopbackHosts {
            XCTAssertEqual(LocalNetworkAddressClassifier.classify(host), .loopback, "Expected loopback for \(host)")
            XCTAssertTrue(LocalNetworkAddressClassifier.isLoopback(host), host)
            XCTAssertFalse(LocalNetworkAddressClassifier.mayRequireLocalNetworkPermission(host), host)
        }

        let lanHosts = [
            "10.0.0.1",
            "10.0.2.2",
            "172.16.0.1",
            "172.31.255.254",
            "192.168.1.5",
            "169.254.1.1",
            "100.64.0.1",
            "fc00::1",
            "fd00::1",
            "fe80::1",
            "fe80::1%en0",
            "::ffff:192.168.1.5",
            "::ffff:c0a8:105",
            "[::ffff:10.0.0.1]",
            "nas.local",
            "router",
            "proxy.lan",
        ]
        for host in lanHosts {
            XCTAssertEqual(LocalNetworkAddressClassifier.classify(host), .localNetwork, "Expected localNetwork for \(host)")
            XCTAssertTrue(LocalNetworkAddressClassifier.isLocalNetwork(host), host)
            XCTAssertTrue(LocalNetworkAddressClassifier.mayRequireLocalNetworkPermission(host), host)
        }

        let publicIPs = [
            "8.8.8.8",
            "1.1.1.1",
            "172.15.255.255",
            "172.32.0.1",
            "100.128.0.1",
            "2001:db8::1",
            "::ffff:8.8.8.8",
        ]
        for host in publicIPs {
            XCTAssertEqual(LocalNetworkAddressClassifier.classify(host), .publicOrRemote, "Expected publicOrRemote for \(host)")
            XCTAssertFalse(LocalNetworkAddressClassifier.mayRequireLocalNetworkPermission(host), host)
        }

        XCTAssertEqual(LocalNetworkAddressClassifier.classify("proxy.example.com"), .publicOrRemote)
        XCTAssertTrue(LocalNetworkAddressClassifier.mayRequireLocalNetworkPermission("proxy.example.com"))
    }
}
