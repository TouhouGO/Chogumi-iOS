import ChogumiModel
import CryptoKit
import Foundation
import Security
import Synchronization

/// 网页会话 Cookie 落盘加解密接口。
/// 加解密失败时一律返回 `nil`，由调用方当作无网页会话处理，不影响 OAuth 登录本身。
public protocol CookieCipher: Sendable {
    func seal(_ plaintext: String) -> String?
    func open(_ sealed: String) -> String?
}

/// 基于 AES-GCM + 系统钥匙串密钥的 Cookie 加解密实现。
/// 优先使用系统钥匙串保存密钥；仅当运行环境缺失钥匙串签名权限（`errSecMissingEntitlement` / `-34018`，如未签名模拟器或侧载包）
/// 且配置了 `fallbackKeyURL` 时，才回退至应用私有目录下的受保护本地密钥文件（`0o600`、排除云备份、iOS 首次解锁后可访问）。
public struct KeychainCookieCipher: CookieCipher {
    enum KeychainKeyError: Error {
        case missingEntitlement
        case status(OSStatus)
    }

    private static let fallbackFileLock = Mutex<Void>(())

    private let keyProvider: @Sendable () throws -> SymmetricKey

    public init(keyProvider: @escaping @Sendable () throws -> SymmetricKey) {
        self.keyProvider = keyProvider
    }

    public init(
        service: String = "io.github.touhougo.chogumi.webcookie",
        account: String = "aes256gcm",
        fallbackKeyURL: URL? = nil
    ) {
        self.init(fallbackKeyURL: fallbackKeyURL) {
            try Self.loadOrCreateKeychainKey(service: service, account: account)
        }
    }

    init(
        fallbackKeyURL: URL?,
        keychainKeyLoader: @escaping @Sendable () throws -> SymmetricKey
    ) {
        self.keyProvider = {
            do {
                return try keychainKeyLoader()
            } catch KeychainKeyError.missingEntitlement {
                guard let fallbackKeyURL else {
                    throw Failure.storage
                }
                return try Self.loadOrCreateFallbackKey(at: fallbackKeyURL)
            }
        }
    }

    public func seal(_ plaintext: String) -> String? {
        do {
            let key = try keyProvider()
            let sealedBox = try AES.GCM.seal(Data(plaintext.utf8), using: key)
            return sealedBox.combined?.base64EncodedString()
        } catch {
            return nil
        }
    }

    public func open(_ sealed: String) -> String? {
        do {
            guard let combined = Data(base64Encoded: sealed) else { return nil }
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            let key = try keyProvider()
            let decrypted = try AES.GCM.open(sealedBox, using: key)
            return String(data: decrypted, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private static func loadOrCreateKeychainKey(service: String, account: String) throws -> SymmetricKey {
        if let existing = try queryKey(service: service, account: account) {
            return existing
        }

        let newKey = SymmetricKey(size: .bits256)
        let rawData = newKey.withUnsafeBytes { Data($0) }
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: rawData,
        ]
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = try queryKey(service: service, account: account) {
            return existing
        }
        if status == errSecMissingEntitlement {
            throw KeychainKeyError.missingEntitlement
        }
        guard status == errSecSuccess else {
            throw KeychainKeyError.status(status)
        }
        return newKey
    }

    private static func queryKey(service: String, account: String) throws -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        if status == errSecMissingEntitlement {
            throw KeychainKeyError.missingEntitlement
        }
        guard status == errSecSuccess,
              let data = item as? Data,
              data.count == 32 else {
            throw KeychainKeyError.status(status)
        }
        return SymmetricKey(data: data)
    }

    private static func loadOrCreateFallbackKey(at fileURL: URL) throws -> SymmetricKey {
        try fallbackFileLock.withLock { _ in
            let fm = FileManager.default
            let path = fileURL.path(percentEncoded: false)
            if fm.fileExists(atPath: path) {
                let data: Data
                do {
                    data = try Data(contentsOf: fileURL)
                } catch {
                    throw Failure.storage
                }
                guard data.count == 32 else {
                    throw Failure.storage
                }
                return SymmetricKey(data: data)
            }

            let parent = fileURL.deletingLastPathComponent()
            let parentPath = parent.path(percentEncoded: false)
            if !fm.fileExists(atPath: parentPath) {
                do {
                    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                    var dirValues = URLResourceValues()
                    dirValues.isExcludedFromBackup = true
                    var mutableParent = parent
                    try mutableParent.setResourceValues(dirValues)
                } catch {
                    throw Failure.storage
                }
            }

            let newKey = SymmetricKey(size: .bits256)
            let rawData = newKey.withUnsafeBytes { Data($0) }
            let tempURL = parent.appending(
                path: ".\(fileURL.lastPathComponent).\(UUID().uuidString).tmp",
                directoryHint: .notDirectory
            )
            var attributes: [FileAttributeKey: Any] = [
                .posixPermissions: NSNumber(value: Int16(0o600)),
            ]
            #if os(iOS)
            attributes[.protectionKey] = FileProtectionType.completeUntilFirstUserAuthentication
            #endif

            guard fm.createFile(
                atPath: tempURL.path(percentEncoded: false),
                contents: rawData,
                attributes: attributes
            ) else {
                throw Failure.storage
            }

            do {
                var fileValues = URLResourceValues()
                fileValues.isExcludedFromBackup = true
                var mutableTemp = tempURL
                try mutableTemp.setResourceValues(fileValues)
                try fm.moveItem(at: tempURL, to: fileURL)
            } catch {
                try? fm.removeItem(at: tempURL)
                throw Failure.storage
            }

            return newKey
        }
    }
}
