import ChogumiModel
@testable import ChogumiNetRoute
import Foundation
import XCTest

final class NetworkDiagnosticsTests: XCTestCase {
    private let allOkSites: [HostProbeTarget: SiteProbeResult] = [
        .main: .ok(statusCode: 200, latencyMs: 85),
        .api: .ok(statusCode: 200, latencyMs: 120),
        .next: .ok(statusCode: 200, latencyMs: 95),
        .image: .ok(statusCode: 200, latencyMs: 42),
    ]

    func testStatusAndFailureClassifiersDistinguishAllStages() {
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 200, latencyMs: 12), .ok(statusCode: 200, latencyMs: 12))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 302, latencyMs: 15), .ok(statusCode: 302, latencyMs: 15))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 403, latencyMs: 20), .blocked(statusCode: 403, latencyMs: 20))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 429, latencyMs: 25), .blocked(statusCode: 429, latencyMs: 25))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 451, latencyMs: 30), .blocked(statusCode: 451, latencyMs: 30))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 407, latencyMs: 18), .networkFailed(.proxyUnavailable))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 404, latencyMs: 19), .serverError(statusCode: 404, latencyMs: 19))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 502, latencyMs: 300), .serverError(statusCode: 502, latencyMs: 300))
        XCTAssertEqual(classifyProbeHttpStatus(statusCode: 522, latencyMs: 500), .serverError(statusCode: 522, latencyMs: 500))

        XCTAssertEqual(classifyAuthHttpStatus(statusCode: 200, latencyMs: 40), .valid(statusCode: 200, latencyMs: 40))
        XCTAssertEqual(classifyAuthHttpStatus(statusCode: 401, latencyMs: 35), .expired(statusCode: 401, latencyMs: 35))
        XCTAssertEqual(classifyAuthHttpStatus(statusCode: 403, latencyMs: 36), .error(statusCode: 403, failureReason: nil))
        XCTAssertEqual(classifyAuthHttpStatus(statusCode: 503, latencyMs: 90), .error(statusCode: 503, failureReason: nil))

        XCTAssertEqual(classifyDirectUpstreamReason("tls: handshake failure"), .tlsFailed)
        XCTAssertEqual(classifyDirectUpstreamReason("x509: certificate signed by unknown authority"), .tlsFailed)
        XCTAssertEqual(classifyDirectUpstreamReason("encrypted client hello rejected"), .tlsFailed)
        XCTAssertEqual(classifyDirectUpstreamReason("ech_config invalid"), .tlsFailed)
        XCTAssertEqual(classifyDirectUpstreamReason("context deadline exceeded"), .timeout)
        XCTAssertEqual(classifyDirectUpstreamReason("read tcp: i/o timeout"), .timeout)
        XCTAssertEqual(classifyDirectUpstreamReason("dial tcp 104.16.0.1:443: connection refused"), .directUnavailable)

        XCTAssertEqual(classifyProbeFailure(URLError(.cannotFindHost)), .dnsFailed)
        XCTAssertEqual(classifyProbeFailure(URLError(.dnsLookupFailed)), .dnsFailed)
        XCTAssertEqual(classifyProbeFailure(URLError(.secureConnectionFailed)), .tlsFailed)
        XCTAssertEqual(classifyProbeFailure(URLError(.timedOut)), .timeout)
        XCTAssertEqual(classifyProbeFailure(URLError(.cannotConnectToHost), usedProxy: false, reachedTLS: false), .connectionFailed)
        XCTAssertEqual(classifyProbeFailure(URLError(.cannotConnectToHost), usedProxy: true, reachedTLS: false), .proxyUnavailable)
        XCTAssertEqual(classifyProbeFailure(URLError(.networkConnectionLost), usedProxy: true, reachedTLS: true), .connectionFailed)
        XCTAssertEqual(classifyProbeFailure(DirectECHError.engineStopped), .directUnavailable)
        XCTAssertEqual(classifyProbeFailure(DirectECHError.echFailed("handshake")), .tlsFailed)
    }

    func testDiagnoseNetworkVerdictPriorityAndDirectActionEligibility() {
        // 1. 空结果或网络层失败优先归为 .networkBlocked；仅系统网络 + 支持直连附带 .enableDirect。
        let emptySystem = diagnoseNetwork(results: [:], route: .system, directSupported: true, auth: .guest)
        XCTAssertEqual(emptySystem.verdict, .networkBlocked)
        XCTAssertEqual(emptySystem.tone, .error)
        XCTAssertEqual(emptySystem.primaryAction, .enableDirect)

        let emptyNoDirect = diagnoseNetwork(results: [:], route: .system, directSupported: false, auth: .guest)
        XCTAssertNil(emptyNoDirect.primaryAction)

        let emptyProxy = diagnoseNetwork(results: [:], route: .proxy, directSupported: true, auth: .guest)
        XCTAssertNil(emptyProxy.primaryAction)

        // 2. 两站传输失败压过其余站点的 5xx。
        var twoNetFails = allOkSites
        twoNetFails[.main] = .networkFailed(.tlsFailed)
        twoNetFails[.api] = .networkFailed(.timeout)
        twoNetFails[.next] = .serverError(statusCode: 502, latencyMs: 200)
        let netBlocked = diagnoseNetwork(results: twoNetFails, route: .system, directSupported: true, auth: .guest)
        XCTAssertEqual(netBlocked.verdict, .networkBlocked)
        XCTAssertEqual(netBlocked.affectedSites, [.main, .api])
        XCTAssertEqual(netBlocked.failureReasons, [.tlsFailed, .timeout])
        XCTAssertEqual(netBlocked.primaryAction, .enableDirect)

        // 3. 单站传输失败且其余全部正常，仍归为 .networkBlocked。
        var loneNetFail = allOkSites
        loneNetFail[.image] = .networkFailed(.dnsFailed)
        let singleNetBlocked = diagnoseNetwork(results: loneNetFail, route: .direct, directSupported: true, auth: .guest)
        XCTAssertEqual(singleNetBlocked.verdict, .networkBlocked)
        XCTAssertNil(singleNetBlocked.primaryAction)

        // 4. 两站及以上 5xx 归为 .serverOutage（即使另有单站传输波动）。
        var outageSites = allOkSites
        outageSites[.api] = .serverError(statusCode: 502, latencyMs: 310)
        outageSites[.next] = .serverError(statusCode: 522, latencyMs: 800)
        outageSites[.image] = .networkFailed(.timeout)
        let outage = diagnoseNetwork(results: outageSites, route: .system, directSupported: true, auth: .guest)
        XCTAssertEqual(outage.verdict, .serverOutage)
        XCTAssertEqual(outage.tone, .error)
        XCTAssertEqual(outage.affectedSites, [.api, .next])
        XCTAssertEqual(outage.statusCodes, [502, 522])
        XCTAssertNil(outage.primaryAction)

        // 5. 403 / 429 / 451 归为 .blockedOrRateLimited，优先级高于单站 5xx。
        var blockedSites = allOkSites
        blockedSites[.main] = .blocked(statusCode: 403, latencyMs: 70)
        blockedSites[.next] = .serverError(statusCode: 500, latencyMs: 140)
        let blocked = diagnoseNetwork(results: blockedSites, route: .proxy, directSupported: true, auth: .guest)
        XCTAssertEqual(blocked.verdict, .blockedOrRateLimited)
        XCTAssertEqual(blocked.tone, .warning)
        XCTAssertEqual(blocked.affectedSites, [.main])
        XCTAssertEqual(blocked.statusCodes, [403])

        // 6. 单站 5xx 归为 .partialServerError，优先级高于登录态异常。
        var partialSites = allOkSites
        partialSites[.next] = .serverError(statusCode: 503, latencyMs: 220)
        let partial = diagnoseNetwork(
            results: partialSites,
            route: .system,
            directSupported: true,
            auth: .loggedIn(token: .expired(statusCode: 401, latencyMs: 50), webSession: .ready)
        )
        XCTAssertEqual(partial.verdict, .partialServerError)
        XCTAssertEqual(partial.affectedSites, [.next])
        XCTAssertEqual(partial.statusCodes, [503])

        // 7. 全站正常但令牌 401 -> .authExpired。
        let expired = diagnoseNetwork(
            results: allOkSites,
            route: .direct,
            directSupported: true,
            auth: .loggedIn(token: .expired(statusCode: 401, latencyMs: 45), webSession: .ready)
        )
        XCTAssertEqual(expired.verdict, .authExpired)
        XCTAssertEqual(expired.tone, .warning)
        XCTAssertEqual(expired.statusCodes, [401])

        // 8. 全站正常但凭据读取失败或 `/v0/me` 异常 -> .authCheckFailed。
        let storageFailed = diagnoseNetwork(
            results: allOkSites,
            route: .system,
            directSupported: true,
            auth: .storageError
        )
        XCTAssertEqual(storageFailed.verdict, .authCheckFailed)

        let authHttpFailed = diagnoseNetwork(
            results: allOkSites,
            route: .system,
            directSupported: true,
            auth: .loggedIn(token: .error(statusCode: 503, failureReason: nil), webSession: .absent)
        )
        XCTAssertEqual(authHttpFailed.verdict, .authCheckFailed)
        XCTAssertEqual(authHttpFailed.statusCodes, [503])

        // 9. 全站正常且令牌有效（或游客）-> .allOk。
        let allOkLoggedIn = diagnoseNetwork(
            results: allOkSites,
            route: .direct,
            directSupported: true,
            auth: .loggedIn(token: .valid(statusCode: 200, latencyMs: 60), webSession: .ready)
        )
        XCTAssertEqual(allOkLoggedIn.verdict, .allOk)
        XCTAssertEqual(allOkLoggedIn.tone, .ok)
    }

    func testFormatDiagnosticReportProducesDeterministicRedactedSummaryAndSanitizesVersion() {
        let shanghai = TimeZone(secondsFromGMT: 8 * 3600)!
        // 2026-12-07 12:30:45 +08:00 = 1796617845000 ms
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        let targetDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12, minute: 30, second: 45))!
        let checkedAtMillis = Int64(targetDate.timeIntervalSince1970 * 1000)

        let sites: [HostProbeTarget: SiteProbeResult] = [
            .main: .ok(statusCode: 200, latencyMs: 88),
            .api: .ok(statusCode: 200, latencyMs: 145),
            .next: .serverError(statusCode: 502, latencyMs: 312),
            .image: .networkFailed(.timeout),
        ]
        let auth: AuthCheckResult = .loggedIn(
            token: .valid(statusCode: 200, latencyMs: 73),
            webSession: .unreadable
        )
        let diagnosis = diagnoseNetwork(
            results: sites,
            route: .proxy,
            directSupported: true,
            auth: auth
        )

        let report = formatDiagnosticReport(
            appVersion: "0.1.0 (1)\r\ninjected-line",
            checkedAtMillis: checkedAtMillis,
            timeZone: shanghai,
            results: sites,
            auth: auth,
            diagnosis: diagnosis
        )

        let expected = """
        Chogumi 连接诊断报告
        版本：0.1.0 (1)  injected-line
        时间：2026-12-07 12:30:45
        线路：代理
        诊断结论：Bangumi 部分服务异常（新接口 502）

        站点探测：
        - 网页 (bgm.tv)：正常 (HTTP 200, 88 ms)
        - 接口 (api.bgm.tv)：正常 (HTTP 200, 145 ms)
        - 新接口 (next.bgm.tv)：服务端异常 (HTTP 502, 312 ms)
        - 图片 (lain.bgm.tv)：连接超时 (TIMEOUT)

        登录态（仅状态，不含凭据）：
        - 授权令牌：有效（HTTP 200）
        - 网页会话：本机密钥失效
        """
        XCTAssertEqual(report, expected)

        // 内部快照的反射与描述字符串亦严禁暴露用户名、UID 与访问令牌。
        let secretSession = AccountSession(generation: 3, userId: 987654, username: "secret_handle", hasToken: true)
        let localSnapshot = DiagnosticLocalSessionSnapshot.loggedIn(
            session: secretSession,
            accessToken: "super-secret-bearer-token",
            webSession: .ready
        )
        XCTAssertFalse(String(describing: localSnapshot).contains("987654"))
        XCTAssertFalse(String(describing: localSnapshot).contains("secret_handle"))
        XCTAssertFalse(String(describing: localSnapshot).contains("super-secret-bearer-token"))
        XCTAssertFalse(String(reflecting: localSnapshot).contains("super-secret-bearer-token"))
    }
}
