@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import CryptoKit
import Foundation
import Security
import Synchronization
import XCTest

private final class StubWebTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Bool, Int) async throws -> (Data, HTTPURLResponse)

    private let calls = Mutex<[URLRequest]>([])
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var recordedRequests: [URLRequest] {
        calls.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let index = calls.withLock { list in
            let current = list.count
            list.append(request)
            return current
        }
        return try await handler(request, followRedirects, index)
    }

    static func response(url: URL, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }
}

final class WebSessionRepositoryAndFallbackTests: XCTestCase {
    func testKeychainCookieCipherSealOpenAndCorruptHandling() {
        let key = SymmetricKey(size: .bits256)
        let cipher = KeychainCookieCipher { key }

        let sealed = cipher.seal("chii_auth=value; expires=1")
        XCTAssertNotNil(sealed)
        XCTAssertEqual(cipher.open(sealed!), "chii_auth=value; expires=1")
        XCTAssertNil(cipher.open("not-valid-base64!!!"))
        XCTAssertNil(cipher.open(Data("too-short".utf8).base64EncodedString()))

        let brokenCipher = KeychainCookieCipher { throw Failure.storage }
        XCTAssertNil(brokenCipher.seal("cookie"))
        XCTAssertNil(brokenCipher.open(sealed!))
    }

    func testKeychainCookieCipherFallsBackToProtectedFileOnlyOnMissingEntitlement() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi-cookie-cipher-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fallbackURL = tempDir.appending(path: "chogumi_webcookie.key")

        // 1. Keychain returns errSecMissingEntitlement (-34018) -> creates 0o600 backup-excluded fallback key and round-trips
        let firstCipher = KeychainCookieCipher(
            fallbackKeyURL: fallbackURL,
            keychainKeyLoader: { throw KeychainCookieCipher.KeychainKeyError.missingEntitlement }
        )
        let plaintext = "chii_auth=test-cookie-value; chii_sid=abc"
        let sealed = try XCTUnwrap(firstCipher.seal(plaintext))
        XCTAssertEqual(firstCipher.open(sealed), plaintext)

        // Verify persisted key file length, 0o600 permissions, and excluded from backup
        let keyData = try Data(contentsOf: fallbackURL)
        XCTAssertEqual(keyData.count, 32)
        let attrs = try FileManager.default.attributesOfItem(atPath: fallbackURL.path(percentEncoded: false))
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(perms, 0o600)
        let resourceValues = try fallbackURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true)

        // 2. A fresh instance reuses the persisted fallback key and decrypts existing ciphertext
        let secondCipher = KeychainCookieCipher(
            fallbackKeyURL: fallbackURL,
            keychainKeyLoader: { throw KeychainCookieCipher.KeychainKeyError.missingEntitlement }
        )
        XCTAssertEqual(secondCipher.open(sealed), plaintext)

        // 3. Without fallbackKeyURL, -34018 still returns nil
        let noFallbackCipher = KeychainCookieCipher(
            fallbackKeyURL: nil,
            keychainKeyLoader: { throw KeychainCookieCipher.KeychainKeyError.missingEntitlement }
        )
        XCTAssertNil(noFallbackCipher.seal(plaintext))
        XCTAssertNil(noFallbackCipher.open(sealed))

        // 4. Non--34018 Keychain errors MUST NOT fall back to disk
        let nonEntitlementURL = tempDir.appending(path: "should_not_exist.key")
        let otherErrorCipher = KeychainCookieCipher(
            fallbackKeyURL: nonEntitlementURL,
            keychainKeyLoader: { throw KeychainCookieCipher.KeychainKeyError.status(errSecInteractionNotAllowed) }
        )
        XCTAssertNil(otherErrorCipher.seal(plaintext))
        XCTAssertNil(otherErrorCipher.open(sealed))
        XCTAssertFalse(FileManager.default.fileExists(atPath: nonEntitlementURL.path(percentEncoded: false)))
    }

    func testWebSessionRepositoryDiscardsMismatchedUIDAndRequiresWebLogin() async throws {
        let store = TokenStore(backend: InMemoryTokenStorageBackend())
        let pending = try await store.beginSession(accessToken: "tok-1", refreshToken: "ref-1")
        let session = try await store.completeSession(pending, userId: 100, username: "albert")

        let key = SymmetricKey(size: .bits256)
        let cipher = KeychainCookieCipher { key }

        // Privacy page reports CHOBITS_UID = 999 instead of 100
        let wrongUIDHTML = #"<script>var CHOBITS_UID = 999;</script><input type="hidden" name="formhash" value="f1">"#
        let transport = StubWebTransport { request, _, _ in
            (Data(wrongUIDHTML.utf8), StubWebTransport.response(url: request.url!, status: 200))
        }
        let repo = WebSessionRepository(
            tokenStore: store,
            cipher: cipher,
            api: WebSessionAPI(transport: transport)
        )

        try await repo.save(for: session, session: WebSession(cookie: "chii_auth=old"))
        let savedCookie = try await store.webCookie(for: session)
        XCTAssertNotNil(savedCookie)

        do {
            try await repo.perform(knownSession: session) { gh in "/disconnect/200?gh=\(gh)" }
            XCTFail("Expected webLoginRequired")
        } catch let failure as Failure {
            XCTAssertEqual(failure, .rejected(.webLoginRequired))
        }

        // Mismatched web cookie must be cleared, while OAuth session remains signed in
        let clearedCookie = try await store.webCookie(for: session)
        XCTAssertNil(clearedCookie)
        let currentSession = try await store.session()
        XCTAssertTrue(currentSession.isAuthenticated)
    }

    func testWebSessionLocalStatusAndReadLocalAuthDiagnosticSnapshotAreStrictlyReadOnly() async throws {
        let backend = InMemoryTokenStorageBackend()
        let store = TokenStore(backend: backend)
        let key1 = SymmetricKey(size: .bits256)
        let key2 = SymmetricKey(size: .bits256)
        let activeKey = Mutex(key1)
        let cipher = KeychainCookieCipher { activeKey.withLock { $0 } }

        let transport = StubWebTransport { _, _, _ in
            XCTFail("Read-only localStatus and readLocalAuthDiagnosticSnapshot must never issue network requests")
            throw Failure.offline
        }
        let repo = WebSessionRepository(
            tokenStore: store,
            cipher: cipher,
            api: WebSessionAPI(transport: transport)
        )

        // 1. 游客态返回 .guest。
        let guestSnap = await repo.readLocalAuthDiagnosticSnapshot()
        XCTAssertEqual(guestSnap, .guest)

        // 2. 已登录但未保存网页 Cookie 返回 .absent。
        let pending = try await store.beginSession(accessToken: "secret-oauth-token", refreshToken: "ref-1")
        let session = try await store.completeSession(pending, userId: 42, username: "alice_bgm")
        let absentStatus = try await repo.localStatus(knownSession: session)
        XCTAssertEqual(absentStatus, .absent)
        let absentSnap = await repo.readLocalAuthDiagnosticSnapshot()
        XCTAssertEqual(absentSnap, .loggedIn(session: session, accessToken: "secret-oauth-token", webSession: .absent))
        XCTAssertFalse(String(describing: absentSnap).contains("secret-oauth-token"))
        XCTAssertFalse(String(describing: absentSnap).contains("alice_bgm"))

        // 3. 保存网页 Cookie 后可解开时返回 .ready。
        try await repo.save(for: session, session: WebSession(cookie: "chii_auth=valid_cookie"))
        let readyStatus = try await repo.localStatus(knownSession: session)
        XCTAssertEqual(readyStatus, .ready)
        let readySnap = await repo.readLocalAuthDiagnosticSnapshot()
        XCTAssertEqual(readySnap, .loggedIn(session: session, accessToken: "secret-oauth-token", webSession: .ready))

        // 4. 密钥失效解不开时返回 .unreadable，且绝不清除 TokenStore 中的既有密文。
        activeKey.withLock { $0 = key2 }
        let unreadableStatus = try await repo.localStatus(knownSession: session)
        XCTAssertEqual(unreadableStatus, .unreadable)
        let unreadableSnap = await repo.readLocalAuthDiagnosticSnapshot()
        XCTAssertEqual(unreadableSnap, .loggedIn(session: session, accessToken: "secret-oauth-token", webSession: .unreadable))
        let preservedCookie = try await store.webCookie(for: session)
        XCTAssertNotNil(preservedCookie)
        XCTAssertTrue(transport.recordedRequests.isEmpty)

        // 5. 底层存储读取失败（冷缓存后端抛错）返回 .storageError。
        let failingBackend = InMemoryTokenStorageBackend()
        failingBackend.setLoadError(Failure.storage)
        let failingRepo = WebSessionRepository(
            tokenStore: TokenStore(backend: failingBackend),
            cipher: cipher,
            api: WebSessionAPI(transport: transport)
        )
        let storageErrorSnap = await failingRepo.readLocalAuthDiagnosticSnapshot()
        XCTAssertEqual(storageErrorSnap, .storageError)
    }

    func testOutcomeWebFallbacksMatchServerErrorAndTimeoutRules() async throws {
        // onWebIfServerError triggers on 500, NOT on timeout
        let serverError: Outcome<String> = .failed(.http(status: 500))
        let compensated = try await serverError.onWebIfServerError(reason: .webFallbackUnavailable) {
            "done-via-web"
        }
        XCTAssertEqual(compensated, .success("done-via-web"))

        let timeoutError: Outcome<String> = .failed(.timeout)
        let webCalled = Mutex(false)
        let unchangedTimeout = try await timeoutError.onWebIfServerError(reason: .webFallbackUnavailable) {
            webCalled.withLock { $0 = true }
            return "nope"
        }
        XCTAssertEqual(unchangedTimeout, .failed(.timeout))
        XCTAssertFalse(webCalled.withLock { $0 })

        // Unrecognized web failure converts to the explicit RejectReason, while webLoginRequired passes through
        let failedToVerify = try await serverError.onWebIfServerError(reason: .webFallbackUnavailable) {
            throw Failure.badResponse
        }
        XCTAssertEqual(failedToVerify, .failed(.rejected(.webFallbackUnavailable)))

        let missingWebCookie = try await serverError.onWebIfServerError(reason: .webFallbackUnavailable) {
            throw Failure.rejected(.webLoginRequired)
        }
        XCTAssertEqual(missingWebCookie, .failed(.rejected(.webLoginRequired)))

        let missingScope = try await serverError.onWebIfServerError(reason: .webFallbackUnavailable) {
            throw Failure.rejected(.tokenScopeMissing)
        }
        XCTAssertEqual(missingScope, .failed(.rejected(.tokenScopeMissing)))

        // onWebIfUnconfirmed triggers on BOTH 500 and timeout
        let unconfirmedTimeout = try await timeoutError.onWebIfUnconfirmed(reason: .webFallbackUnavailable) {
            "done-unconfirmed"
        }
        XCTAssertEqual(unconfirmedTimeout, .success("done-unconfirmed"))
    }
}
