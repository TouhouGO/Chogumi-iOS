import ChogumiModel
import Foundation

/// 探测在网络层或线路层的失败阶段分类。
public enum NetworkFailureReason: String, Sendable, Equatable, Hashable, CaseIterable {
    /// 域名解析失败。
    case dnsFailed = "DNS_FAILED"
    /// TLS / ECH 握手或证书校验失败。
    case tlsFailed = "TLS_FAILED"
    /// 拨号、握手或等待响应超时。
    case timeout = "TIMEOUT"
    /// 代理未连接、需要代理认证（407）或无法与代理建立隧道。
    case proxyUnavailable = "PROXY_UNAVAILABLE"
    /// 直连核心未运行或无法通过直连核心抵达上游边缘节点。
    case directUnavailable = "DIRECT_UNAVAILABLE"
    /// 其他连接失败（连接被拒、重置或断网）。
    case connectionFailed = "CONNECTION_FAILED"

    /// 面向界面与报告的简明失败阶段文案。
    public var displayTitle: String {
        switch self {
        case .dnsFailed:
            "DNS 失败"
        case .tlsFailed:
            "TLS 握手失败"
        case .timeout:
            "连接超时"
        case .proxyUnavailable:
            "代理不可达"
        case .directUnavailable:
            "直连未就绪"
        case .connectionFailed:
            "连接失败"
        }
    }
}

/// 单个站点的探测结果：收到 HTTP 响应时按状态码区分正常、服务端异常与防护限流；未收到响应时区分网络失败阶段。
public enum SiteProbeResult: Sendable, Equatable {
    /// 站点正常响应（2xx 或 3xx，不跟随跳转）。
    case ok(statusCode: Int, latencyMs: Int)
    /// 服务端异常（5xx 含 Cloudflare 520–526 等源站错误，或探测端点返回非预期状态码）。
    case serverError(statusCode: Int, latencyMs: Int)
    /// 触发站点安全校验、访问受限或频率限制（403 / 429 / 451）。
    case blocked(statusCode: Int, latencyMs: Int)
    /// 请求发出前或传输中失败，未能收到站点 HTTP 响应。
    case networkFailed(NetworkFailureReason)
}

/// 授权令牌的核对状态。
public enum TokenCheckStatus: Sendable, Equatable {
    /// 本机已有登录令牌，本轮尚未向服务端核对（开始诊断前的初始本机快照，或在途换号/连续轮换后的回落态）。
    case localPresent
    /// 经 `GET /v0/me` 核对有效（2xx）。
    case valid(statusCode: Int, latencyMs: Int)
    /// 接口可达，但服务端拒绝当前授权令牌（HTTP 401）。
    case expired(statusCode: Int, latencyMs: Int)
    /// `api.bgm.tv` 不可用，跳过线上 `/v0/me` 核对（仅保留本机凭据状态）。
    case skipped(apiResult: SiteProbeResult)
    /// 核对 `/v0/me` 本身失败（非 2xx / 非 401 的 HTTP 状态码，或网络层失败）。
    case error(statusCode: Int? = nil, failureReason: NetworkFailureReason? = nil)
}

/// 登录态与本机网页会话的只读诊断结果（严格不含用户名、UID、令牌或 Cookie）。
public enum AuthCheckResult: Sendable, Equatable {
    /// 当前未登录（游客浏览）。
    case guest
    /// 读取本机凭据存储失败。
    case storageError
    /// 本机已登录：含授权令牌核对状态与网页会话本机就绪状态。
    case loggedIn(token: TokenCheckStatus, webSession: WebSessionStatus)
}

/// 供连接诊断内部核对与在途令牌轮换比对使用的只读会话快照（绝不向界面或报告暴露账号名、UID、令牌或 Cookie）。
public enum DiagnosticLocalSessionSnapshot: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    case guest
    case storageError
    case loggedIn(session: AccountSession, accessToken: String, webSession: WebSessionStatus)

    public var description: String {
        switch self {
        case .guest:
            "DiagnosticLocalSessionSnapshot.guest"
        case .storageError:
            "DiagnosticLocalSessionSnapshot.storageError"
        case .loggedIn(_, _, let webSession):
            "DiagnosticLocalSessionSnapshot.loggedIn(redacted, webSession: \(webSession.rawValue))"
        }
    }

    public var debugDescription: String {
        description
    }
}

/// 为连接诊断提供本机登录态与网页会话就绪状态的只读读取器（绝不触发令牌刷新、绝不清理任何本机凭据）。
public protocol DiagnosticAuthReading: Sendable {
    func readLocalSnapshot() async -> DiagnosticLocalSessionSnapshot
}

/// 固定返回游客态的只读读取器（用于未接入认证底座的纯网络测试或独立场景）。
public struct GuestDiagnosticAuthReader: DiagnosticAuthReading {
    public init() {}

    public func readLocalSnapshot() async -> DiagnosticLocalSessionSnapshot {
        .guest
    }
}

/// 连接诊断单站点格的状态：探测中或已取得结构化探测结果。
public enum DiagnosticSiteState: Sendable, Equatable {
    case pending
    case done(SiteProbeResult)
}

/// 连接诊断结论类型：纯函数 `diagnoseNetwork` 的唯一判定结果，界面卡片与脱敏报告共用。
public enum DiagnosisVerdict: String, Sendable, Equatable, Hashable, CaseIterable {
    /// 四个站点与当前线路均正常（已登录且令牌有效，或为游客）。
    case allOk = "ALL_OK"
    /// 四个站点与当前线路均正常，但授权令牌已被服务端拒绝（HTTP 401）。
    case authExpired = "AUTH_EXPIRED"
    /// 四个公开站点均正常，但本机凭据读取失败或 `/v0/me` 核对异常。
    case authCheckFailed = "AUTH_CHECK_FAILED"
    /// 仅单个站点返回服务端异常（5xx / 52x 等局部故障）。
    case partialServerError = "PARTIAL_SERVER_ERROR"
    /// 两个及以上站点返回服务端异常（Bangumi 服务端异常）。
    case serverOutage = "SERVER_OUTAGE"
    /// 至少一个站点返回访问受限或限流（403 / 429 / 451）。
    case blockedOrRateLimited = "BLOCKED_OR_RATE_LIMITED"
    /// 当前线路无法连上站点（DNS / TLS / 超时 / 代理或直连不可用）。
    case networkBlocked = "NETWORK_BLOCKED"
}

/// 诊断结论卡片的语义色调。
public enum DiagnosisTone: String, Sendable, Equatable, Hashable {
    case ok
    case warning
    case error
}

/// 诊断结论卡片推荐的主操作。
public enum DiagnosisAction: String, Sendable, Equatable, Hashable {
    /// 仅在系统网络、设备支持直连且网络层受阻时出现：打开直连确认弹窗。
    case enableDirect
}

/// 一次完整诊断的结构化结论。
public struct NetworkDiagnosis: Sendable, Equatable {
    public let verdict: DiagnosisVerdict
    public let tone: DiagnosisTone
    public let route: RouteMode
    public let affectedSites: [HostProbeTarget]
    public let statusCodes: [Int]
    public let failureReasons: [NetworkFailureReason]
    public let primaryAction: DiagnosisAction?

    public init(
        verdict: DiagnosisVerdict,
        tone: DiagnosisTone,
        route: RouteMode,
        affectedSites: [HostProbeTarget] = [],
        statusCodes: [Int] = [],
        failureReasons: [NetworkFailureReason] = [],
        primaryAction: DiagnosisAction? = nil
    ) {
        self.verdict = verdict
        self.tone = tone
        self.route = route
        self.affectedSites = affectedSites
        self.statusCodes = statusCodes
        self.failureReasons = failureReasons
        self.primaryAction = primaryAction
    }
}

/// 已完成的一轮连接诊断快照。
public struct DiagnosticCompletedRound: Sendable, Equatable {
    public let roundId: UInt64
    public let sites: [HostProbeTarget: SiteProbeResult]
    public let auth: AuthCheckResult
    public let diagnosis: NetworkDiagnosis
    public let checkedAtMillis: Int64

    public init(
        roundId: UInt64,
        sites: [HostProbeTarget: SiteProbeResult],
        auth: AuthCheckResult,
        diagnosis: NetworkDiagnosis,
        checkedAtMillis: Int64
    ) {
        self.roundId = roundId
        self.sites = sites
        self.auth = auth
        self.diagnosis = diagnosis
        self.checkedAtMillis = checkedAtMillis
    }

    /// 供「已复制」按钮状态按轮次序号与完成时刻精确键控，重新诊断后自动复位。
    public var copyKey: String {
        "\(roundId):\(checkedAtMillis)"
    }
}

/// 连接诊断一轮的生命周期状态：未测（或切换线路/账号后清空）、诊断中、已完成。
public enum DiagnosticState: Sendable, Equatable {
    case idle
    case running(
        roundId: UInt64,
        sites: [HostProbeTarget: DiagnosticSiteState],
        auth: AuthCheckResult? = nil
    )
    case completed(DiagnosticCompletedRound)

    /// 读取指定站点在当前状态下的单元状态（`.idle` 时返回 `nil`）。
    public func siteState(for target: HostProbeTarget) -> DiagnosticSiteState? {
        switch self {
        case .idle:
            return nil
        case .running(_, let sites, _):
            return sites[target]
        case .completed(let completed):
            return completed.sites[target].map(DiagnosticSiteState.done)
        }
    }
}

/// 附加在探测 `URLError.userInfo` 上的内部结构化诊断元数据键，用于零文本嗅探区分线路故障与连接阶段。
internal enum NetRouteDiagnosticUserInfo {
    static let failureReasonKey = "io.github.touhougo.chogumi.netroute.failureReason"
    static let usedProxyKey = "io.github.touhougo.chogumi.netroute.usedProxy"
    static let reachedTLSKey = "io.github.touhougo.chogumi.netroute.reachedTLS"

    static func tagging(
        _ error: URLError,
        reason: NetworkFailureReason? = nil,
        usedProxy: Bool? = nil,
        reachedTLS: Bool? = nil
    ) -> URLError {
        var info = error.userInfo
        if let reason {
            info[failureReasonKey] = reason.rawValue
        }
        if let usedProxy {
            info[usedProxyKey] = usedProxy
        }
        if let reachedTLS {
            info[reachedTLSKey] = reachedTLS
        }
        return URLError(error.code, userInfo: info)
    }

    static func failureReason(from error: any Error) -> NetworkFailureReason? {
        guard let urlError = error as? URLError,
              let raw = urlError.userInfo[failureReasonKey] as? String else {
            return nil
        }
        return NetworkFailureReason(rawValue: raw)
    }

    static func callFlags(from error: any Error) -> (usedProxy: Bool?, reachedTLS: Bool?) {
        guard let urlError = error as? URLError else {
            return (nil, nil)
        }
        let usedProxy = urlError.userInfo[usedProxyKey] as? Bool
        let reachedTLS = urlError.userInfo[reachedTLSKey] as? Bool
        return (usedProxy, reachedTLS)
    }
}

/// 将站点探测的 HTTP 状态码映射为结构化结果（2xx/3xx 正常，403/429/451 受限，407 代理不可达，其余归服务端异常）。
public func classifyProbeHttpStatus(statusCode: Int, latencyMs: Int) -> SiteProbeResult {
    switch statusCode {
    case 200...399:
        return .ok(statusCode: statusCode, latencyMs: latencyMs)
    case 403, 429, 451:
        return .blocked(statusCode: statusCode, latencyMs: latencyMs)
    case 407:
        return .networkFailed(.proxyUnavailable)
    default:
        return .serverError(statusCode: statusCode, latencyMs: latencyMs)
    }
}

/// 将 `/v0/me` 登录态核对的状态码映射为令牌状态。
public func classifyAuthHttpStatus(statusCode: Int, latencyMs: Int) -> TokenCheckStatus {
    switch statusCode {
    case 200...299:
        return .valid(statusCode: statusCode, latencyMs: latencyMs)
    case 401:
        return .expired(statusCode: statusCode, latencyMs: latencyMs)
    default:
        return .error(statusCode: statusCode, failureReason: nil)
    }
}

/// 将直连核心回传的上游失败原因归类为 `NetworkFailureReason`。
public func classifyDirectUpstreamReason(_ reason: String) -> NetworkFailureReason {
    let normalized = reason.lowercased()
    if normalized.contains("tls:")
        || normalized.contains("x509:")
        || normalized.contains("encrypted client hello")
        || normalized.range(of: #"\bech\b|ech[-_]"#, options: .regularExpression) != nil {
        return .tlsFailed
    }
    if normalized.contains("deadline exceeded")
        || normalized.contains("i/o timeout")
        || normalized.contains("timeout") {
        return .timeout
    }
    return .directUnavailable
}

/// 按异常类型与连接阶段将传输失败归类为 `NetworkFailureReason`（不嗅探通用系统本地化错误文案）。
public func classifyProbeFailure(
    _ error: any Error,
    usedProxy: Bool = false,
    reachedTLS: Bool = false
) -> NetworkFailureReason {
    if let taggedReason = NetRouteDiagnosticUserInfo.failureReason(from: error) {
        return taggedReason
    }

    if let echError = error as? DirectECHError {
        switch echError {
        case .echFailed:
            return .tlsFailed
        case .engineStopped, .failedToStart:
            return .directUnavailable
        case .invalidArgument, .hostNotAllowed:
            return .connectionFailed
        }
    }

    let flags = NetRouteDiagnosticUserInfo.callFlags(from: error)
    let effectiveUsedProxy = flags.usedProxy ?? usedProxy
    let effectiveReachedTLS = flags.reachedTLS ?? reachedTLS

    if let urlError = error as? URLError {
        switch urlError.code {
        case .userAuthenticationRequired:
            return effectiveUsedProxy ? .proxyUnavailable : .connectionFailed
        case .cannotFindHost, .dnsLookupFailed:
            if effectiveUsedProxy && !effectiveReachedTLS {
                return .proxyUnavailable
            }
            return .dnsFailed
        case .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired:
            return .tlsFailed
        case .timedOut:
            return .timeout
        default:
            break
        }
    }

    if effectiveUsedProxy && !effectiveReachedTLS {
        return .proxyUnavailable
    }
    return .connectionFailed
}

/// 纯函数诊断判定引擎：按四个站点探测结果、当前生效线路、设备是否支持直连与登录态结果推导唯一结论。
///
/// 优先级：
/// 1. 网络层受阻（2 个及以上站点传输失败，或仅有传输失败且无服务端/防护响应，或无探测结果）-> `.networkBlocked`；
/// 2. 多数站点服务端 5xx/52x（2 个及以上）-> `.serverOutage`；
/// 3. 任一站点 403/429/451 -> `.blockedOrRateLimited`；
/// 4. 单个站点 5xx/52x -> `.partialServerError`；
/// 5. 全站正常但 OAuth 令牌返回 401 -> `.authExpired`；
/// 6. 全站正常但本机凭据不可读或 `/v0/me` 核对失败 -> `.authCheckFailed`；
/// 7. 其余 -> `.allOk`。
public func diagnoseNetwork(
    results: [HostProbeTarget: SiteProbeResult],
    route: RouteMode,
    directSupported: Bool,
    auth: AuthCheckResult
) -> NetworkDiagnosis {
    let entries: [(HostProbeTarget, SiteProbeResult)] = HostProbeTarget.allCases.compactMap { site in
        results[site].map { (site, $0) }
    }
    let enableDirectIfEligible: DiagnosisAction? =
        (route == .system && directSupported) ? .enableDirect : nil

    guard !entries.isEmpty else {
        return NetworkDiagnosis(
            verdict: .networkBlocked,
            tone: .error,
            route: route,
            primaryAction: enableDirectIfEligible
        )
    }

    var netFailSites: [HostProbeTarget] = []
    var netFailReasons: [NetworkFailureReason] = []
    var serverFailSites: [HostProbeTarget] = []
    var serverFailCodes: [Int] = []
    var blockedSites: [HostProbeTarget] = []
    var blockedCodes: [Int] = []

    for (site, result) in entries {
        switch result {
        case .ok:
            break
        case .networkFailed(let reason):
            netFailSites.append(site)
            if !netFailReasons.contains(reason) {
                netFailReasons.append(reason)
            }
        case .serverError(let statusCode, _):
            serverFailSites.append(site)
            if !serverFailCodes.contains(statusCode) {
                serverFailCodes.append(statusCode)
            }
        case .blocked(let statusCode, _):
            blockedSites.append(site)
            if !blockedCodes.contains(statusCode) {
                blockedCodes.append(statusCode)
            }
        }
    }

    if netFailSites.count >= 2 || (!netFailSites.isEmpty && serverFailSites.isEmpty && blockedSites.isEmpty) {
        return NetworkDiagnosis(
            verdict: .networkBlocked,
            tone: .error,
            route: route,
            affectedSites: netFailSites,
            failureReasons: netFailReasons,
            primaryAction: enableDirectIfEligible
        )
    }

    if serverFailSites.count >= 2 {
        return NetworkDiagnosis(
            verdict: .serverOutage,
            tone: .error,
            route: route,
            affectedSites: serverFailSites,
            statusCodes: serverFailCodes
        )
    }

    if !blockedSites.isEmpty {
        return NetworkDiagnosis(
            verdict: .blockedOrRateLimited,
            tone: .warning,
            route: route,
            affectedSites: blockedSites,
            statusCodes: blockedCodes
        )
    }

    if serverFailSites.count == 1, let singleSite = serverFailSites.first, let singleCode = serverFailCodes.first {
        return NetworkDiagnosis(
            verdict: .partialServerError,
            tone: .warning,
            route: route,
            affectedSites: [singleSite],
            statusCodes: [singleCode]
        )
    }

    if case .loggedIn(.expired(let statusCode, _), _) = auth {
        return NetworkDiagnosis(
            verdict: .authExpired,
            tone: .warning,
            route: route,
            statusCodes: [statusCode]
        )
    }

    switch auth {
    case .storageError:
        return NetworkDiagnosis(
            verdict: .authCheckFailed,
            tone: .warning,
            route: route
        )
    case .loggedIn(.error(let statusCode, let failureReason), _):
        return NetworkDiagnosis(
            verdict: .authCheckFailed,
            tone: .warning,
            route: route,
            statusCodes: statusCode.map { [$0] } ?? [],
            failureReasons: failureReason.map { [$0] } ?? []
        )
    default:
        break
    }

    return NetworkDiagnosis(
        verdict: .allOk,
        tone: .ok,
        route: route
    )
}

/// 连接诊断界面与脱敏报告共享的单一真源展示文案映射（严格不含任何用户身份、令牌、Cookie 或代理地址）。
public enum NetworkDiagnosticCopy {
    public enum AuthChipTone: Sendable, Equatable {
        case ok
        case warning
        case error
        case neutral
    }

    public struct AuthChipSpec: Sendable, Equatable, Identifiable {
        public let id: String
        public let label: String
        public let symbolName: String
        public let tone: AuthChipTone

        public init(id: String, label: String, symbolName: String, tone: AuthChipTone) {
            self.id = id
            self.label = label
            self.symbolName = symbolName
            self.tone = tone
        }
    }

    public static func routeLabel(_ route: RouteMode) -> String {
        switch route {
        case .system:
            "系统网络"
        case .direct:
            "直连"
        case .proxy:
            "代理"
        }
    }

    public static func siteImpactDescription(_ site: HostProbeTarget) -> String {
        switch site {
        case .main:
            "旧站网页与部分依赖网页会话的写操作可能受影响"
        case .api:
            "条目详情、搜索与进度同步可能受影响；社区与网页端仍可访问"
        case .next:
            "首页、社区与动态可能无法加载；条目浏览与部分进度仍可使用"
        case .image:
            "封面与头像可能加载失败，文字内容与操作不受影响"
        }
    }

    public static func authSkipReason(_ apiResult: SiteProbeResult) -> String {
        switch apiResult {
        case .serverError:
            "接口服务端异常"
        case .blocked:
            "接口受限或限流"
        case .networkFailed, .ok:
            "接口不可达"
        }
    }

    public static func authSubtitle(for auth: AuthCheckResult) -> String {
        switch auth {
        case .guest:
            return "当前为游客浏览，仅使用公开只读接口"
        case .storageError:
            return "无法读取本机登录凭据，请稍后重试或重新登录"
        case .loggedIn(let token, let webSession):
            switch token {
            case .localPresent:
                if webSession == .unreadable {
                    return "本机网页会话密钥已失效，需要账号密码重新登录；开始诊断时将同步核对授权令牌"
                }
                return "开始诊断时同步核对授权令牌是否仍有效"
            case .skipped(let apiResult):
                return "\(authSkipReason(apiResult))，跳过线上令牌核对（仅读取本机凭据状态）"
            case .expired(let statusCode, _):
                return "接口可正常访问，但当前授权令牌被服务端拒绝（HTTP \(statusCode)）"
            case .error(let statusCode, _):
                if let statusCode {
                    return "公开接口正常，但核对登录态返回 HTTP \(statusCode)，未能确认令牌状态"
                }
                return "公开接口正常，但核对登录态时连接中断，未能确认令牌状态"
            case .valid:
                switch webSession {
                case .ready:
                    return "授权令牌与网页会话均处于就绪状态"
                case .absent:
                    return "授权令牌正常；如需网页会话容灾（部分写操作），请改用账号密码登录"
                case .unreadable:
                    return "授权令牌正常，但本机网页会话密钥已失效；如需网页容灾，请改用账号密码重新登录"
                }
            }
        }
    }

    public static func authChips(for auth: AuthCheckResult) -> [AuthChipSpec] {
        switch auth {
        case .guest:
            return [
                AuthChipSpec(
                    id: "guest",
                    label: "未登录（游客）",
                    symbolName: "person.crop.circle",
                    tone: .neutral
                ),
            ]
        case .storageError:
            return [
                AuthChipSpec(
                    id: "storage-error",
                    label: "本机凭据读取失败",
                    symbolName: "xmark.circle.fill",
                    tone: .error
                ),
            ]
        case .loggedIn(let token, let webSession):
            let tokenChip: AuthChipSpec
            let isTokenValid: Bool
            let isCheckedOnline: Bool

            switch token {
            case .localPresent:
                isTokenValid = false
                isCheckedOnline = false
                tokenChip = AuthChipSpec(
                    id: "token-local",
                    label: "本机已有授权令牌",
                    symbolName: "info.circle",
                    tone: .neutral
                )
            case .valid:
                isTokenValid = true
                isCheckedOnline = true
                tokenChip = AuthChipSpec(
                    id: "token-valid",
                    label: "授权令牌有效",
                    symbolName: "checkmark.circle.fill",
                    tone: .ok
                )
            case .expired(let statusCode, _):
                isTokenValid = false
                isCheckedOnline = true
                tokenChip = AuthChipSpec(
                    id: "token-expired",
                    label: "授权令牌已失效（\(statusCode)）",
                    symbolName: "xmark.circle.fill",
                    tone: .error
                )
            case .skipped:
                isTokenValid = false
                isCheckedOnline = false
                tokenChip = AuthChipSpec(
                    id: "token-skipped",
                    label: "令牌未核对",
                    symbolName: "info.circle",
                    tone: .neutral
                )
            case .error:
                isTokenValid = false
                isCheckedOnline = false
                tokenChip = AuthChipSpec(
                    id: "token-error",
                    label: "令牌核对异常",
                    symbolName: "exclamationmark.triangle.fill",
                    tone: .warning
                )
            }

            let webChip: AuthChipSpec
            switch webSession {
            case .ready:
                if isTokenValid {
                    webChip = AuthChipSpec(
                        id: "web-ready",
                        label: "网页会话就绪",
                        symbolName: "checkmark.circle.fill",
                        tone: .ok
                    )
                } else {
                    webChip = AuthChipSpec(
                        id: "web-saved",
                        label: "网页会话已保存",
                        symbolName: "checkmark.circle",
                        tone: .neutral
                    )
                }
            case .absent:
                webChip = AuthChipSpec(
                    id: "web-absent",
                    label: "无网页会话",
                    symbolName: "info.circle",
                    tone: isCheckedOnline ? .warning : .neutral
                )
            case .unreadable:
                webChip = AuthChipSpec(
                    id: "web-unreadable",
                    label: "网页会话密钥失效",
                    symbolName: "exclamationmark.triangle.fill",
                    tone: .warning
                )
            }

            return [tokenChip, webChip]
        }
    }

    public static func verdictSymbolName(for verdict: DiagnosisVerdict) -> String {
        switch verdict {
        case .allOk:
            "checkmark.circle.fill"
        case .authExpired:
            "person.badge.key"
        case .authCheckFailed, .partialServerError:
            "exclamationmark.triangle.fill"
        case .serverOutage:
            "exclamationmark.icloud"
        case .blockedOrRateLimited:
            "exclamationmark.shield"
        case .networkBlocked:
            "wifi.slash"
        }
    }

    public static func verdictTitle(for diagnosis: NetworkDiagnosis) -> String {
        switch diagnosis.verdict {
        case .allOk:
            return "服务与当前线路正常"
        case .authExpired:
            return "站点与线路正常，但登录凭据已失效"
        case .authCheckFailed:
            return "站点与线路正常，但登录态核对未完成"
        case .partialServerError:
            let site = diagnosis.affectedSites.first ?? .main
            let code = diagnosis.statusCodes.first ?? 500
            return "Bangumi 部分服务异常（\(site.displayTitle) \(code)）"
        case .serverOutage:
            return "Bangumi 服务端异常"
        case .blockedOrRateLimited:
            let codes = diagnosis.statusCodes.map(String.init).joined(separator: " / ")
            return "触发站点防护或限流（\(codes)）"
        case .networkBlocked:
            return "当前线路无法连上 bgm.tv"
        }
    }

    public static func verdictBody(
        for diagnosis: NetworkDiagnosis,
        auth: AuthCheckResult,
        directSupported: Bool
    ) -> String {
        switch diagnosis.verdict {
        case .allOk:
            let route = routeLabel(diagnosis.route)
            if case .loggedIn(_, let webSession) = auth {
                switch webSession {
                case .unreadable:
                    return "bgm.tv 四个站点均正常响应，当前线路（\(route)）工作正常。本机网页会话密钥已失效，部分依赖网页容灾的写操作需用账号密码重新登录。"
                case .absent:
                    return "bgm.tv 四个站点均正常响应，当前线路（\(route)）工作正常。当前未保存网页会话，仅部分依赖网页容灾的写操作需用账号密码登录。"
                case .ready:
                    break
                }
            }
            return "bgm.tv 四个站点均正常响应，当前线路（\(route)）工作正常。注：本诊断反映主站与接口连通状态，不含个别写接口的服务端逻辑异常。"

        case .authExpired:
            return "bgm.tv 四个站点均正常响应，但当前授权令牌返回 401（已过期或被撤销）。请返回设置底部退出后重新登录。"

        case .authCheckFailed:
            if auth == .storageError {
                return "bgm.tv 四个站点均正常响应，但本机登录凭据读取失败。请稍后重试；若反复出现，可返回设置退出后重新登录。"
            }
            if !diagnosis.statusCodes.isEmpty {
                let codes = diagnosis.statusCodes.map(String.init).joined(separator: " / ")
                return "bgm.tv 四个站点均正常响应，但核对登录态返回 HTTP \(codes)，未能确认令牌是否有效。这不是本地网络问题，可稍后再测。"
            }
            return "bgm.tv 四个站点均正常响应，但核对登录态时连接中断，未能确认令牌是否有效。可稍后再测。"

        case .partialServerError:
            let site = diagnosis.affectedSites.first ?? .main
            let code = diagnosis.statusCodes.first ?? 500
            return "\(site.host) 返回 HTTP \(code)，\(siteImpactDescription(site))。等待站点恢复即可。"

        case .serverOutage:
            let codes = diagnosis.statusCodes.map(String.init).joined(separator: " / ")
            return "当前线路可到达边缘节点，但多个站点返回 HTTP \(codes)。这不是本地网络或客户端的问题，无需改代理或重装，等待 bgm.tv 恢复即可。"

        case .blockedOrRateLimited:
            if diagnosis.route == .proxy {
                return "当前代理出口可能被 Cloudflare 拦截或触发频率限制，建议切换代理节点后再测。"
            }
            return "当前网络出口触发了站点安全校验或频率限制，建议稍后再试或切换网络环境。"

        case .networkBlocked:
            switch diagnosis.route {
            case .system:
                if directSupported {
                    return "站点在连接或握手阶段失败，当前网络可能拦截了 bgm.tv。可尝试打开上方的「直连」，或配置代理后再测。"
                }
                return "站点在连接或握手阶段失败，当前网络可能无法直达 bgm.tv。可尝试切换网络环境或配置代理后再测。"
            case .proxy:
                return "经当前代理无法连上 bgm.tv，请检查代理软件是否正在运行，或更换出口节点后再测。"
            case .direct:
                return "经直连无法连上 bgm.tv，边缘节点可能暂时波动。可先切回系统网络或改用代理对比测试。"
            }
        }
    }

    public static func reportTokenSummary(for auth: AuthCheckResult) -> String {
        switch auth {
        case .guest:
            return "未登录（游客）"
        case .storageError:
            return "本机凭据读取失败"
        case .loggedIn(let token, _):
            switch token {
            case .localPresent:
                return "未核对（本机已有）"
            case .valid(let statusCode, _):
                return "有效（HTTP \(statusCode)）"
            case .expired(let statusCode, _):
                return "已失效（HTTP \(statusCode)）"
            case .skipped(let apiResult):
                return "未核对（\(authSkipReason(apiResult))）"
            case .error(let statusCode, let failureReason):
                if let statusCode {
                    return "核对异常（HTTP \(statusCode)）"
                }
                if let failureReason {
                    return "核对异常（\(failureReason.displayTitle)）"
                }
                return "令牌核对异常"
            }
        }
    }

    public static func reportWebSessionSummary(for auth: AuthCheckResult) -> String {
        switch auth {
        case .guest:
            return "无"
        case .storageError:
            return "本机凭据读取失败"
        case .loggedIn(_, let webSession):
            switch webSession {
            case .ready:
                return "本机已保存"
            case .absent:
                return "未保存"
            case .unreadable:
                return "本机密钥失效"
            }
        }
    }
}

/// 生成可复制的脱敏诊断报告（纯函数）。
///
/// 仅输出版本号、按 `timeZone` 格式化的本地时间、线路类型（不含代理主机与端口）、四站状态/状态码/耗时、登录态摘要与诊断结论；
/// 从接口签名上彻底隔离用户名、UID、OAuth 令牌、Cookie、代理地址与本机文件路径。
public func formatDiagnosticReport(
    appVersion: String,
    checkedAtMillis: Int64,
    timeZone: TimeZone,
    results: [HostProbeTarget: SiteProbeResult],
    auth: AuthCheckResult,
    diagnosis: NetworkDiagnosis
) -> String {
    let cleanVersion = sanitizeDiagnosticSingleLine(appVersion)
    let resolvedVersion = cleanVersion.isEmpty ? "-" : cleanVersion
    let timestamp = formatDiagnosticTimestamp(millis: checkedAtMillis, timeZone: timeZone)

    var lines: [String] = []
    lines.append("Chogumi 连接诊断报告")
    lines.append("版本：\(resolvedVersion)")
    lines.append("时间：\(timestamp)")
    lines.append("线路：\(NetworkDiagnosticCopy.routeLabel(diagnosis.route))")
    lines.append("诊断结论：\(NetworkDiagnosticCopy.verdictTitle(for: diagnosis))")
    lines.append("")
    lines.append("站点探测：")

    for site in HostProbeTarget.allCases {
        let summary: String
        switch results[site] {
        case nil:
            summary = "未测"
        case .ok(let statusCode, let latencyMs):
            summary = "正常 (HTTP \(statusCode), \(latencyMs) ms)"
        case .serverError(let statusCode, let latencyMs):
            summary = "服务端异常 (HTTP \(statusCode), \(latencyMs) ms)"
        case .blocked(let statusCode, let latencyMs):
            summary = "受限或限流 (HTTP \(statusCode), \(latencyMs) ms)"
        case .networkFailed(let reason):
            summary = "\(reason.displayTitle) (\(reason.rawValue))"
        }
        lines.append("- \(site.displayTitle) (\(site.host))：\(summary)")
    }

    lines.append("")
    lines.append("登录态（仅状态，不含凭据）：")
    lines.append("- 授权令牌：\(NetworkDiagnosticCopy.reportTokenSummary(for: auth))")
    lines.append("- 网页会话：\(NetworkDiagnosticCopy.reportWebSessionSummary(for: auth))")
    return lines.joined(separator: "\n")
}

private func sanitizeDiagnosticSingleLine(_ value: String) -> String {
    value
        .replacingOccurrences(of: "\r", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func formatDiagnosticTimestamp(millis: Int64, timeZone: TimeZone) -> String {
    let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let year = comps.year ?? 1970
    let month = comps.month ?? 1
    let day = comps.day ?? 1
    let hour = comps.hour ?? 0
    let minute = comps.minute ?? 0
    let second = comps.second ?? 0
    return String(format: "%04d-%02d-%02d %02d:%02d:%02d", year, month, day, hour, minute, second)
}
