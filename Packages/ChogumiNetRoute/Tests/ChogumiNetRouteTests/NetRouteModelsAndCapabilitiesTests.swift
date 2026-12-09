@testable import ChogumiNetRoute
import Foundation
import XCTest

final class NetRouteModelsAndCapabilitiesTests: XCTestCase {
    func testCapabilitiesBuildDefaultAndIsAnyRouteEnabled() {
        let allDisabled = NetworkRouteCapabilities(
            allowsDirectECH: false,
            allowsProxy: false,
            showsLoginNetworkEntry: false
        )
        XCTAssertFalse(allDisabled.isAnyRouteEnabled)

        let proxyOnly = NetworkRouteCapabilities(
            allowsDirectECH: false,
            allowsProxy: true,
            showsLoginNetworkEntry: true
        )
        XCTAssertTrue(proxyOnly.isAnyRouteEnabled)

        let directOnly = NetworkRouteCapabilities(
            allowsDirectECH: true,
            allowsProxy: false,
            showsLoginNetworkEntry: true
        )
        XCTAssertTrue(directOnly.isAnyRouteEnabled)

        let buildDefault = NetworkRouteCapabilities.buildDefault
        #if CHOGUMI_DISABLE_NETWORK_ROUTING
        XCTAssertFalse(buildDefault.allowsDirectECH)
        XCTAssertFalse(buildDefault.allowsProxy)
        XCTAssertFalse(buildDefault.showsLoginNetworkEntry)
        XCTAssertFalse(buildDefault.isAnyRouteEnabled)
        #elseif CHOGUMI_DISABLE_DIRECT_ECH
        XCTAssertFalse(buildDefault.allowsDirectECH)
        XCTAssertTrue(buildDefault.allowsProxy)
        XCTAssertTrue(buildDefault.showsLoginNetworkEntry)
        XCTAssertTrue(buildDefault.isAnyRouteEnabled)
        #else
        XCTAssertTrue(buildDefault.allowsDirectECH)
        XCTAssertTrue(buildDefault.allowsProxy)
        XCTAssertTrue(buildDefault.showsLoginNetworkEntry)
        XCTAssertTrue(buildDefault.isAnyRouteEnabled)
        #endif
    }

    func testSanitizeHostStripsSchemesCredentialsPathsQueriesPortsAndIPv6Brackets() {
        XCTAssertEqual(ProxyDraft.sanitizeHost("  192.168.1.5  "), "192.168.1.5")
        XCTAssertEqual(ProxyDraft.sanitizeHost("http://127.0.0.1:7890"), "127.0.0.1")
        XCTAssertEqual(ProxyDraft.sanitizeHost("https://proxy.example.com:8443/path?a=1#frag"), "proxy.example.com")
        XCTAssertEqual(ProxyDraft.sanitizeHost("socks5://user:pass@proxy.lan:1080/path"), "proxy.lan")
        XCTAssertEqual(ProxyDraft.sanitizeHost("socks5h://u:p@ss@proxy.lan:1080/x?y=1"), "proxy.lan")
        XCTAssertEqual(ProxyDraft.sanitizeHost("proxy.lan:8080"), "proxy.lan")
        XCTAssertEqual(ProxyDraft.sanitizeHost("a b"), "a")
        XCTAssertEqual(ProxyDraft.sanitizeHost("[::1]"), "::1")
        XCTAssertEqual(ProxyDraft.sanitizeHost("[2001:db8::1]:1080"), "2001:db8::1")
        XCTAssertEqual(ProxyDraft.sanitizeHost("socks5h://user:pass@[fe80::1]:1080/path?q=1"), "fe80::1")
        XCTAssertEqual(ProxyDraft.sanitizeHost("fe80::1"), "fe80::1")
        XCTAssertEqual(ProxyDraft.sanitizeHost("proxy_lan"), "proxylan")
    }

    func testSanitizePortTextRetainsMaxFiveDigits() {
        XCTAssertEqual(ProxyDraft.sanitizePortText("1080"), "1080")
        XCTAssertEqual(ProxyDraft.sanitizePortText("655356"), "65535")
        XCTAssertEqual(ProxyDraft.sanitizePortText("8a0 "), "80")
        XCTAssertEqual(ProxyDraft.sanitizePortText("abc"), "")
    }

    func testProxyDraftValidationCoversValidAndInvalidCases() {
        let validIPv4 = ProxyDraft(kind: .socks5, host: "127.0.0.1", portText: "1080")
        XCTAssertEqual(
            validIPv4.validatedConfig(),
            .valid(ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080, authEnabled: false), nil)
        )

        let validBracketedIPv6 = ProxyDraft(kind: .http, host: "[::1]", portText: "8080")
        XCTAssertEqual(
            validBracketedIPv6.validatedConfig(),
            .valid(ProxyConfig(kind: .http, host: "::1", port: 8080, authEnabled: false), nil)
        )

        let validPastedURL = ProxyDraft(kind: .http, host: "http://proxy.lan:7890/foo?q=1", portText: "7890")
        XCTAssertEqual(
            validPastedURL.validatedConfig(),
            .valid(ProxyConfig(kind: .http, host: "proxy.lan", port: 7890, authEnabled: false), nil)
        )

        XCTAssertEqual(ProxyDraft(host: "", portText: "1080").validatedConfig(), .invalid(.emptyHost))
        XCTAssertEqual(ProxyDraft(host: "   ", portText: "1080").validatedConfig(), .invalid(.emptyHost))
        XCTAssertEqual(ProxyDraft(host: "proxy.", portText: "1080").validatedConfig(), .invalid(.invalidHost))
        XCTAssertEqual(ProxyDraft(host: "999.999.999.999", portText: "1080").validatedConfig(), .invalid(.invalidHost))
        XCTAssertEqual(ProxyDraft(host: "1.2.3", portText: "1080").validatedConfig(), .invalid(.invalidHost))
        XCTAssertEqual(ProxyDraft(host: ":::", portText: "1080").validatedConfig(), .invalid(.invalidHost))
        XCTAssertEqual(ProxyDraft(host: "-bad.host", portText: "1080").validatedConfig(), .invalid(.invalidHost))

        XCTAssertEqual(ProxyDraft(host: "127.0.0.1", portText: "").validatedConfig(), .invalid(.emptyPort))
        XCTAssertEqual(ProxyDraft(host: "127.0.0.1", portText: "0").validatedConfig(), .invalid(.invalidPort))
        XCTAssertEqual(ProxyDraft(host: "127.0.0.1", portText: "65536").validatedConfig(), .invalid(.invalidPort))
        XCTAssertEqual(ProxyDraft(host: "127.0.0.1", portText: "80a").validatedConfig(), .invalid(.invalidPort))

        let authMissingUser = ProxyDraft(
            host: "127.0.0.1",
            portText: "1080",
            authEnabled: true,
            username: "   ",
            password: "secret"
        )
        XCTAssertEqual(authMissingUser.validatedConfig(), .invalid(.missingCredentials))

        let authMissingPass = ProxyDraft(
            host: "127.0.0.1",
            portText: "1080",
            authEnabled: true,
            username: "alice",
            password: ""
        )
        XCTAssertEqual(authMissingPass.validatedConfig(), .invalid(.missingCredentials))

        let authValid = ProxyDraft(
            kind: .socks5,
            host: "127.0.0.1",
            portText: "1080",
            authEnabled: true,
            username: " alice ",
            password: " p@ss "
        )
        XCTAssertEqual(
            authValid.validatedConfig(),
            .valid(
                ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080, authEnabled: true),
                ProxyCredentials(username: "alice", password: " p@ss ")
            )
        )

        // 关闭身份验证时即使草稿里残留了账号密码，也绝不返回凭据。
        let authDisabledWithResidue = ProxyDraft(
            kind: .http,
            host: "127.0.0.1",
            portText: "7890",
            authEnabled: false,
            username: "alice",
            password: "secret"
        )
        XCTAssertEqual(
            authDisabledWithResidue.validatedConfig(),
            .valid(ProxyConfig(kind: .http, host: "127.0.0.1", port: 7890, authEnabled: false), nil)
        )
    }

    func testCredentialsAndDraftDescriptionsRedactSecrets() throws {
        let credentials = ProxyCredentials(username: "secret-user", password: "super-secret-password")
        XCTAssertFalse(String(describing: credentials).contains("secret-user"))
        XCTAssertFalse(String(describing: credentials).contains("super-secret-password"))
        XCTAssertFalse(String(reflecting: credentials).contains("super-secret-password"))

        let draft = ProxyDraft(
            kind: .http,
            host: "127.0.0.1",
            portText: "7890",
            authEnabled: true,
            username: "secret-user",
            password: "super-secret-password"
        )
        XCTAssertFalse(String(describing: draft).contains("secret-user"))
        XCTAssertFalse(String(describing: draft).contains("super-secret-password"))
        XCTAssertFalse(String(reflecting: draft).contains("super-secret-password"))

        let draftWithEmbeddedCredentials = ProxyDraft(
            kind: .socks5,
            host: "socks5://secretUser:secretPass@proxy.example.com:1080/path?q=1",
            portText: "1080abc",
            authEnabled: false
        )
        XCTAssertEqual(
            draftWithEmbeddedCredentials.host,
            "socks5://secretUser:secretPass@proxy.example.com:1080/path?q=1"
        )
        XCTAssertEqual(draftWithEmbeddedCredentials.nonSecretSnapshot.host, "proxy.example.com")
        XCTAssertEqual(draftWithEmbeddedCredentials.nonSecretSnapshot.portText, "1080")
        XCTAssertFalse(String(describing: draftWithEmbeddedCredentials).contains("secretUser"))
        XCTAssertFalse(String(describing: draftWithEmbeddedCredentials).contains("secretPass"))

        let directNonSecret = ProxyDraftNonSecret(
            kind: .http,
            host: "http://secretUser:secretPass@proxy.example.com:8080/test",
            portText: "8080x",
            authEnabled: false
        )
        XCTAssertEqual(directNonSecret.host, "proxy.example.com")
        XCTAssertEqual(directNonSecret.portText, "8080")

        var mutatedNonSecret = directNonSecret
        mutatedNonSecret.host = "socks5://mutUser:mutPass@proxy.example.com:1080/p"
        mutatedNonSecret.portText = "1080z"
        let encoded = try XCTUnwrap(try? JSONEncoder().encode(mutatedNonSecret))
        let encodedText = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertFalse(encodedText.contains("mutUser"))
        XCTAssertFalse(encodedText.contains("mutPass"))
        XCTAssertTrue(encodedText.contains("proxy.example.com"))

        let legacyDirtyJSON = Data(#"{"authEnabled":false,"host":"socks5://oldUser:oldPass@proxy.example.com:1080/p","kind":"socks5","portText":"1080!"}"#.utf8)
        let decoded = try JSONDecoder().decode(ProxyDraftNonSecret.self, from: legacyDirtyJSON)
        XCTAssertEqual(decoded.host, "proxy.example.com")
        XCTAssertEqual(decoded.portText, "1080")
    }

    func testHostProbeTargetsAndSummaryTitles() {
        XCTAssertEqual(HostProbeTarget.main.host, "bgm.tv")
        XCTAssertEqual(HostProbeTarget.main.probeMethod, "HEAD")
        XCTAssertEqual(HostProbeTarget.main.probeURL.absoluteString, "https://bgm.tv/")
        XCTAssertEqual(HostProbeTarget.api.host, "api.bgm.tv")
        XCTAssertEqual(HostProbeTarget.api.probeMethod, "GET")
        XCTAssertEqual(HostProbeTarget.api.probeURL.absoluteString, "https://api.bgm.tv/v0/episodes?subject_id=1&limit=1")
        XCTAssertEqual(HostProbeTarget.next.host, "next.bgm.tv")
        XCTAssertEqual(HostProbeTarget.next.probeMethod, "GET")
        XCTAssertEqual(HostProbeTarget.next.probeURL.absoluteString, "https://next.bgm.tv/p1/channels/2/tags?limit=1")
        XCTAssertEqual(HostProbeTarget.image.host, "lain.bgm.tv")
        XCTAssertEqual(HostProbeTarget.image.probeMethod, "HEAD")
        XCTAssertEqual(HostProbeTarget.image.probeURL.absoluteString, "https://lain.bgm.tv/pic/user/l/icon.jpg")

        let caps = NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true)
        XCTAssertEqual(
            NetRouteSnapshot(
                mode: .system,
                directState: .idle,
                proxyStatus: .fillIn,
                confirmedProxy: nil,
                isProxyRouteActive: false,
                draft: ProxyDraft(),
                capabilities: caps
            ).routeSummaryTitle,
            "系统网络"
        )
        XCTAssertEqual(
            NetRouteSnapshot(
                mode: .direct,
                directState: .active,
                proxyStatus: .fillIn,
                confirmedProxy: nil,
                isProxyRouteActive: false,
                draft: ProxyDraft(),
                capabilities: caps
            ).routeSummaryTitle,
            "直连"
        )
        // 代理开关打开但尚未连接激活时，底层传输仍走系统网络。
        XCTAssertEqual(
            NetRouteSnapshot(
                mode: .proxy,
                directState: .idle,
                proxyStatus: .fillIn,
                confirmedProxy: nil,
                isProxyRouteActive: false,
                draft: ProxyDraft(kind: .socks5),
                capabilities: caps
            ).routeSummaryTitle,
            "系统网络"
        )
        XCTAssertEqual(
            NetRouteSnapshot(
                mode: .proxy,
                directState: .idle,
                proxyStatus: .fillIn,
                confirmedProxy: ProxyConfig(kind: .http, host: "127.0.0.1", port: 7890, authEnabled: true),
                isProxyRouteActive: false,
                draft: ProxyDraft(kind: .http),
                capabilities: caps
            ).routeSummaryTitle,
            "系统网络"
        )
        // 已激活代理期间编辑草稿改选类型但未应用，仍以已确认代理类型为准。
        XCTAssertEqual(
            NetRouteSnapshot(
                mode: .proxy,
                directState: .idle,
                proxyStatus: .changed,
                confirmedProxy: ProxyConfig(kind: .http, host: "127.0.0.1", port: 7890),
                isProxyRouteActive: true,
                draft: ProxyDraft(kind: .socks5),
                capabilities: caps
            ).routeSummaryTitle,
            "HTTP 代理"
        )
        XCTAssertEqual(
            NetRouteSnapshot(
                mode: .proxy,
                directState: .idle,
                proxyStatus: .connected,
                confirmedProxy: ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080),
                isProxyRouteActive: true,
                draft: ProxyDraft(),
                capabilities: caps
            ).routeSummaryTitle,
            "SOCKS5 代理"
        )
    }
}
