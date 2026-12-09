import ChogumiModel
import Foundation
import Synchronization

#if !CHOGUMI_DISABLE_DIRECT_ECH && !CHOGUMI_DISABLE_NETWORK_ROUTING
import ChogumiECHCore
#endif

/// 直连 ECH 核心错误类型。
public enum DirectECHError: Error, Sendable, Equatable {
    case invalidArgument(String)
    case hostNotAllowed(String)
    case echFailed(String)
    case engineStopped
    case failedToStart(String)
}

/// 直连（ECH）底层传输引擎抽象；生产环境由 `GoDirectECHEngine` 桥接 Go C-ABI 核心，测试可注入确定性替身。
public protocol DirectECHEngine: Sendable {
    func start(
        initialECHBase64: String?,
        onECHConfig: @escaping @Sendable (String) -> Void
    ) throws
    func roundTrip(_ request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, HTTPURLResponse)
    func resetNetwork()
    func stop()
}

/// C-ABI 编解码与错误码映射纯函数集合（独立于二进制核心，便于跨构建模式全量单测）。
public enum DirectECHBridgeCodec {
    public static let okCode: Int32 = 0
    public static let invalidArgCode: Int32 = 1
    public static let hostNotAllowedCode: Int32 = 2
    public static let cancelledCode: Int32 = 3
    public static let timeoutCode: Int32 = 4
    public static let echFailedCode: Int32 = 5
    public static let networkErrorCode: Int32 = 6
    public static let stoppedCode: Int32 = 7

    /// 将 `URLRequest` 请求头编码为 JSON 二维数组 `[[name, value]]`。
    public static func encodeRequestHeaders(_ headers: [String: String]?) throws -> String {
        guard let headers, !headers.isEmpty else {
            return "[]"
        }
        let pairs: [[String]] = headers
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { [$0.key, $0.value] }
        let data = try JSONEncoder().encode(pairs)
        guard let json = String(data: data, encoding: .utf8) else {
            throw DirectECHError.invalidArgument("无法编码请求头为 UTF-8 JSON")
        }
        return json
    }

    /// 将 C-ABI 返回的多值响应头 JSON `[[name, value]]` 合并为 `HTTPURLResponse` 兼容字典。
    ///
    /// 多条 `Set-Cookie` 按 Foundation `HTTPCookie.cookies(withResponseHeaderFields:for:)` 约定
    /// 以 `", "` 连接，确保 `WebLoginAPI` 与 `WebSessionAPI` 完整解析每条 Cookie；
    /// `Location` 保留首条值不做拼接；其余同名响应头按 RFC 9110 以 `", "` 合并。
    public static func decodeResponseHeaders(_ jsonString: String?) throws -> [String: String] {
        guard let jsonString, !jsonString.isEmpty else {
            return [:]
        }
        guard let data = jsonString.data(using: .utf8) else {
            throw Failure.badResponse
        }
        let pairs: [[String]]
        do {
            pairs = try JSONDecoder().decode([[String]].self, from: data)
        } catch {
            throw Failure.badResponse
        }

        var canonicalKeys: [String: String] = [:]
        var merged: [String: String] = [:]

        for pair in pairs {
            guard pair.count == 2 else { continue }
            let rawName = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawName.isEmpty else { continue }
            let value = pair[1]
            let lowered = rawName.lowercased()

            if lowered == "set-cookie" {
                let key = canonicalKeys[lowered] ?? "Set-Cookie"
                canonicalKeys[lowered] = key
                if let existing = merged[key] {
                    merged[key] = "\(existing), \(value)"
                } else {
                    merged[key] = value
                }
            } else if lowered == "location" {
                let key = canonicalKeys[lowered] ?? "Location"
                canonicalKeys[lowered] = key
                if merged[key] == nil {
                    merged[key] = value
                }
            } else {
                let key = canonicalKeys[lowered] ?? rawName
                canonicalKeys[lowered] = key
                if let existing = merged[key] {
                    merged[key] = "\(existing), \(value)"
                } else {
                    merged[key] = value
                }
            }
        }

        return merged
    }

    /// 按 C-ABI 响应状态码与多值响应头 JSON 构造标准 `HTTPURLResponse`。
    public static func buildHTTPURLResponse(
        url: URL,
        statusCode: Int,
        headersJSON: String?
    ) throws -> HTTPURLResponse {
        let headerFields = try decodeResponseHeaders(headersJSON)
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headerFields
        ) else {
            throw Failure.badResponse
        }
        return response
    }

    /// 将 C-ABI 错误码映射为与 `ChogumiNetwork.FailureMapper` 语义一致的 Swift 错误。
    public static func mapError(code: Int32, message: String?, url: URL?) -> any Error {
        let detail = (message?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        var userInfo: [String: Any] = [:]
        if let detail {
            userInfo[NSLocalizedDescriptionKey] = detail
        }
        if let url {
            userInfo[NSURLErrorFailingURLErrorKey] = url
        }

        switch code {
        case invalidArgCode:
            return DirectECHError.invalidArgument(detail ?? "无效的请求参数")
        case hostNotAllowedCode:
            return DirectECHError.hostNotAllowed(detail ?? "目标主机不在直连白名单内")
        case cancelledCode:
            return CancellationError()
        case timeoutCode:
            userInfo[NetRouteDiagnosticUserInfo.failureReasonKey] = NetworkFailureReason.timeout.rawValue
            return URLError(.timedOut, userInfo: userInfo)
        case echFailedCode:
            userInfo[NetRouteDiagnosticUserInfo.failureReasonKey] = NetworkFailureReason.tlsFailed.rawValue
            return URLError(.secureConnectionFailed, userInfo: userInfo)
        case networkErrorCode:
            let classified = classifyDirectUpstreamReason(detail ?? "")
            userInfo[NetRouteDiagnosticUserInfo.failureReasonKey] = classified.rawValue
            return URLError(.networkConnectionLost, userInfo: userInfo)
        case stoppedCode:
            userInfo[NetRouteDiagnosticUserInfo.failureReasonKey] = NetworkFailureReason.directUnavailable.rawValue
            return URLError(.cannotConnectToHost, userInfo: userInfo)
        default:
            userInfo[NetRouteDiagnosticUserInfo.failureReasonKey] = NetworkFailureReason.directUnavailable.rawValue
            return URLError(.unknown, userInfo: userInfo)
        }
    }
}

/// 当构建宏禁用直连 ECH 时的占位实现，避免引用任何底层 C 符号。
public struct DisabledDirectECHEngine: DirectECHEngine {
    public init() {}

    public func start(
        initialECHBase64: String?,
        onECHConfig: @escaping @Sendable (String) -> Void
    ) throws {
        throw DirectECHError.failedToStart("当前构建版本未启用直连功能")
    }

    public func roundTrip(_ request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        throw DirectECHError.engineStopped
    }

    public func resetNetwork() {}

    public func stop() {}
}

/// 返回当前构建配置对应的默认直连 ECH 引擎。
public func makeDefaultDirectECHEngine() -> any DirectECHEngine {
    #if !CHOGUMI_DISABLE_DIRECT_ECH && !CHOGUMI_DISABLE_NETWORK_ROUTING
    return GoDirectECHEngine()
    #else
    return DisabledDirectECHEngine()
    #endif
}

#if !CHOGUMI_DISABLE_DIRECT_ECH && !CHOGUMI_DISABLE_NETWORK_ROUTING

/// 包装 Go C-ABI (`ChogumiECHCore`) 的生产直连 ECH 引擎。
///
/// 所有阻塞式 `chogumi_ech_roundtrip` 调用均派发至独立并发 `DispatchQueue`，绝不占用 Swift 并发协作线程池；
/// 协程取消通过 `withTaskCancellationHandler` 立即调用 `chogumi_ech_cancel` 终止底层上下文；
/// 回调上下文盒子由 `Unmanaged` 持有并严格在 `chogumi_ech_destroy` 返回之后才释放。
public final class GoDirectECHEngine: DirectECHEngine, @unchecked Sendable {
    private final class CallbackBox: Sendable {
        let onECHConfig: @Sendable (String) -> Void

        init(_ onECHConfig: @escaping @Sendable (String) -> Void) {
            self.onECHConfig = onECHConfig
        }
    }

    private struct HandleState {
        var handle: UInt64 = 0
        var callbackBox: Unmanaged<CallbackBox>?
        var nextRequestID: UInt64 = 1
    }

    private let lifecycleLock = NSLock()
    private let state = Mutex<HandleState>(HandleState())
    private let workerQueue = DispatchQueue(
        label: "io.github.touhougo.chogumi.netroute.ech",
        qos: .userInitiated,
        attributes: .concurrent
    )

    public init() {}

    deinit {
        stop()
    }

    public func start(
        initialECHBase64: String?,
        onECHConfig: @escaping @Sendable (String) -> Void
    ) throws {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        destroyCurrentHandleLocked()

        let box = Unmanaged.passRetained(CallbackBox(onECHConfig))
        let createdHandle: UInt64
        if let initialECHBase64, !initialECHBase64.isEmpty {
            createdHandle = initialECHBase64.withCString { cInitial in
                chogumi_ech_create(cInitial, box.toOpaque(), Self.echConfigCallback)
            }
        } else {
            createdHandle = chogumi_ech_create(nil, box.toOpaque(), Self.echConfigCallback)
        }

        guard createdHandle != 0 else {
            box.release()
            throw DirectECHError.failedToStart("直连核心初始化失败")
        }

        state.withLock { current in
            current.handle = createdHandle
            current.callbackBox = box
        }
    }

    public func roundTrip(_ request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else {
            throw DirectECHError.invalidArgument("请求缺少目标地址")
        }

        let (handle, requestID): (UInt64, UInt64) = state.withLock { current in
            let id = current.nextRequestID
            current.nextRequestID &+= 1
            if current.nextRequestID == 0 {
                current.nextRequestID = 1
            }
            return (current.handle, id)
        }

        guard handle != 0 else {
            throw DirectECHBridgeCodec.mapError(
                code: DirectECHBridgeCodec.stoppedCode,
                message: "直连核心未运行",
                url: url
            )
        }

        try Task.checkCancellation()

        let method = request.httpMethod ?? "GET"
        let urlString = url.absoluteString
        let headersJSON = try DirectECHBridgeCodec.encodeRequestHeaders(request.allHTTPHeaderFields)
        let bodyData = request.httpBody ?? Data()
        let timeoutMs = max(1, Int64((timeoutSeconds * 1000.0).rounded()))
        let isCancelled = Mutex<Bool>(false)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                workerQueue.async {
                    if isCancelled.withLock({ $0 }) {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    var cResponse = ChogumiECHResponse()
                    method.withCString { cMethod in
                        urlString.withCString { cURL in
                            headersJSON.withCString { cHeaders in
                                if bodyData.isEmpty {
                                    chogumi_ech_roundtrip(
                                        handle,
                                        requestID,
                                        cMethod,
                                        cURL,
                                        cHeaders,
                                        nil,
                                        0,
                                        timeoutMs,
                                        &cResponse
                                    )
                                } else {
                                    bodyData.withUnsafeBytes { rawBuffer in
                                        let ptr = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self)
                                        chogumi_ech_roundtrip(
                                            handle,
                                            requestID,
                                            cMethod,
                                            cURL,
                                            cHeaders,
                                            ptr,
                                            bodyData.count,
                                            timeoutMs,
                                            &cResponse
                                        )
                                    }
                                }
                            }
                        }
                    }

                    defer {
                        chogumi_ech_free_response(&cResponse)
                    }

                    if cResponse.error_code != DirectECHBridgeCodec.okCode {
                        let message = cResponse.error_message.map { String(cString: $0) }
                        let error = DirectECHBridgeCodec.mapError(
                            code: cResponse.error_code,
                            message: message,
                            url: url
                        )
                        continuation.resume(throwing: error)
                        return
                    }

                    let responseHeadersJSON = cResponse.headers_json.map { String(cString: $0) }
                    let responseBody: Data
                    if let bodyPtr = cResponse.body_ptr, cResponse.body_len > 0 {
                        responseBody = Data(bytes: bodyPtr, count: cResponse.body_len)
                    } else {
                        responseBody = Data()
                    }

                    do {
                        let httpResponse = try DirectECHBridgeCodec.buildHTTPURLResponse(
                            url: url,
                            statusCode: Int(cResponse.status_code),
                            headersJSON: responseHeadersJSON
                        )
                        continuation.resume(returning: (responseBody, httpResponse))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            isCancelled.withLock { $0 = true }
            chogumi_ech_cancel(handle, requestID)
        }
    }

    public func resetNetwork() {
        let handle = state.withLock { $0.handle }
        guard handle != 0 else { return }
        chogumi_ech_reset_network(handle)
    }

    public func stop() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        destroyCurrentHandleLocked()
    }

    private func destroyCurrentHandleLocked() {
        let (oldHandle, oldBox): (UInt64, Unmanaged<CallbackBox>?) = state.withLock { current in
            let snapshot = (current.handle, current.callbackBox)
            current.handle = 0
            current.callbackBox = nil
            return snapshot
        }

        if oldHandle != 0 {
            chogumi_ech_destroy(oldHandle)
        }
        oldBox?.release()
    }

    private static let echConfigCallback: ChogumiECHConfigCallback = { ctx, rawBase64 in
        guard let ctx, let rawBase64 else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(ctx).takeUnretainedValue()
        let base64 = String(cString: rawBase64)
        guard !base64.isEmpty else { return }
        box.onECHConfig(base64)
    }
}

#endif
