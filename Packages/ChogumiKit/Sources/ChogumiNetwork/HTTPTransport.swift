import ChogumiModel
import Foundation
import Synchronization

/// 底层 HTTP 传输抽象：生产环境走 `URLSessionHTTPTransport`，测试可注入桩实现。
public protocol HTTPTransport: Sendable {
    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse)
}

/// 流式大文件下载连接与分块配置（默认 64 KB 分块、单次读空档超时 30 秒、整包总超时 30 分钟、最多 10 跳重定向）。
public struct HTTPFileDownloadOptions: Sendable, Equatable {
    public static let defaultChunkSizeBytes = 64 * 1024
    public static let defaultStallTimeoutSeconds: TimeInterval = 30
    public static let defaultResourceTimeoutSeconds: TimeInterval = 30 * 60
    public static let defaultMaxRedirects = 10

    public let chunkSizeBytes: Int
    public let stallTimeoutSeconds: TimeInterval
    public let resourceTimeoutSeconds: TimeInterval
    public let maxRedirects: Int

    public init(
        chunkSizeBytes: Int = Self.defaultChunkSizeBytes,
        stallTimeoutSeconds: TimeInterval = Self.defaultStallTimeoutSeconds,
        resourceTimeoutSeconds: TimeInterval = Self.defaultResourceTimeoutSeconds,
        maxRedirects: Int = Self.defaultMaxRedirects
    ) {
        self.chunkSizeBytes = max(1, chunkSizeBytes)
        self.stallTimeoutSeconds = stallTimeoutSeconds > 0 ? stallTimeoutSeconds : Self.defaultStallTimeoutSeconds
        self.resourceTimeoutSeconds = resourceTimeoutSeconds > 0 ? resourceTimeoutSeconds : Self.defaultResourceTimeoutSeconds
        self.maxRedirects = max(0, maxRedirects)
    }
}

/// 单跳流式下载结果：供顶层传输循环逐跳控制重定向上限与跨源无凭证转发。
public enum HTTPStreamHopOutcome: Sendable {
    case redirect(HTTPURLResponse)
    case completed(HTTPURLResponse)
}

/// 流式文件下载传输抽象：
/// - 强制剥离并禁止附带站点 `Authorization` 与 `Cookie`；
/// - 最多跟随 `options.maxRedirects`（默认 10）跳重定向；
/// - 非 2xx 最终响应直接抛 `HTTPStatusError`，不向 `onChunk` 吐出错误页内容；
/// - 2xx 响应先回调一次 `onResponse(response, totalBytes)`，再按不超过 `options.chunkSizeBytes`（默认 64 KB）分块流式回调 `onChunk`。
public protocol HTTPFileDownloadTransport: Sendable {
    func download(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse
}

private final class FileDownloadWriteProgressBox: Sendable {
    private struct Inner {
        var writtenBytes: Int64 = 0
        var totalBytes: Int64?
    }

    private let mutex = Mutex(Inner())

    func setTotal(_ total: Int64?) {
        mutex.withLock { $0.totalBytes = total }
    }

    func addWritten(_ delta: Int) -> (Int64, Int64?) {
        mutex.withLock {
            $0.writtenBytes += Int64(delta)
            return ($0.writtenBytes, $0.totalBytes)
        }
    }
}

public extension HTTPFileDownloadTransport {
    /// 将远端资源按分块流式写入本地文件，并在每块落盘后回调 `(receivedBytes, totalBytes)`。
    @discardableResult
    func downloadToFile(
        _ request: URLRequest,
        destinationURL: URL,
        options: HTTPFileDownloadOptions = HTTPFileDownloadOptions(),
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void = { _, _ in }
    ) async throws -> HTTPURLResponse {
        let fm = FileManager.default
        let parentDir = destinationURL.deletingLastPathComponent()
        do {
            if !fm.fileExists(atPath: parentDir.path(percentEncoded: false)) {
                try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            }
            if fm.fileExists(atPath: destinationURL.path(percentEncoded: false)) {
                try fm.removeItem(at: destinationURL)
            }
            guard fm.createFile(atPath: destinationURL.path(percentEncoded: false), contents: nil) else {
                throw Failure.storage
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.storage
        }

        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: destinationURL)
        } catch {
            try? fm.removeItem(at: destinationURL)
            throw Failure.storage
        }

        let progressState = FileDownloadWriteProgressBox()
        do {
            let response = try await download(
                request,
                options: options,
                onResponse: { _, total in
                    progressState.setTotal(total)
                },
                onChunk: { chunk in
                    try Task.checkCancellation()
                    guard !chunk.isEmpty else { return }
                    do {
                        try handle.write(contentsOf: chunk)
                    } catch {
                        throw Failure.storage
                    }
                    let (written, total) = progressState.addWritten(chunk.count)
                    onProgress(written, total)
                }
            )
            do {
                try handle.close()
            } catch {
                throw Failure.storage
            }
            return response
        } catch {
            try? handle.close()
            try? fm.removeItem(at: destinationURL)
            throw error
        }
    }
}

public extension URLRequest {
    /// Foundation `URLRequest(url:)` 未显式指定超时时的默认秒数。
    static let defaultTimeoutInterval: TimeInterval = 60

    private static let explicitTimeoutPropertyKey = "io.github.touhougo.chogumi.explicitTimeoutInterval"

    /// 返回调用方显式指定的单请求超时秒数；若请求保持未标记的 Foundation 默认 60 秒则返回 `nil`。
    var explicitTimeoutInterval: TimeInterval? {
        if timeoutInterval.isFinite, timeoutInterval > 0, timeoutInterval != Self.defaultTimeoutInterval {
            return timeoutInterval
        }
        if let marked = URLProtocol.property(forKey: Self.explicitTimeoutPropertyKey, in: self) as? NSNumber {
            let value = marked.doubleValue
            if value.isFinite, value > 0, value == timeoutInterval {
                return value
            }
        }
        return nil
    }

    /// 显式设置单请求超时，并经 `URLProtocol` 请求元数据打标以区分 Foundation 默认 60 秒。
    /// 元数据仅保留在内存请求对象中，不写入 HTTP 请求头，并随值拷贝与逐跳重定向保留。
    mutating func setExplicitTimeoutInterval(_ timeout: TimeInterval) {
        guard timeout.isFinite, timeout > 0 else { return }
        if let mutable = (self as NSURLRequest).mutableCopy() as? NSMutableURLRequest {
            mutable.timeoutInterval = timeout
            URLProtocol.setProperty(NSNumber(value: timeout), forKey: Self.explicitTimeoutPropertyKey, in: mutable)
            self = mutable as URLRequest
        } else {
            timeoutInterval = timeout
        }
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

/// 单跳流式 HTTP 执行器：基于独立 `URLSessionDataDelegate` 按块流式回调响应体，
/// 不把整份大文件缓存在内存中，并强制剥离任何站点 `Authorization` 与 `Cookie`。
public enum HTTPStreamSingleHopRunner {
    private static let maxErrorBodyBytes = 16 * 1024

    public static func isRedirectStatusCode(_ statusCode: Int) -> Bool {
        switch statusCode {
        case 301, 302, 303, 307, 308:
            true
        default:
            false
        }
    }

    public static func sanitizedCredentialFreeRequest(
        from original: URLRequest,
        stallTimeoutSeconds: TimeInterval
    ) -> URLRequest {
        var sanitized = original
        sanitized.httpShouldHandleCookies = false
        sanitized.timeoutInterval = stallTimeoutSeconds
        removeHeaderCaseInsensitive(named: "Authorization", from: &sanitized)
        removeHeaderCaseInsensitive(named: "Cookie", from: &sanitized)
        return sanitized
    }

    public static func makeRedirectRequest(
        from original: URLRequest,
        currentURL: URL,
        targetURL: URL,
        statusCode: Int,
        stallTimeoutSeconds: TimeInterval
    ) -> URLRequest {
        var next = sanitizedCredentialFreeRequest(from: original, stallTimeoutSeconds: stallTimeoutSeconds)
        next.url = targetURL

        let currentMethod = (original.httpMethod ?? "GET").uppercased()
        let shouldRewriteToGET: Bool
        switch statusCode {
        case 303:
            shouldRewriteToGET = currentMethod != "GET" && currentMethod != "HEAD"
        case 301, 302:
            shouldRewriteToGET = currentMethod == "POST"
        default:
            shouldRewriteToGET = false
        }

        if shouldRewriteToGET {
            next.httpMethod = "GET"
            next.httpBody = nil
            next.httpBodyStream = nil
            removeHeaderCaseInsensitive(named: "Content-Length", from: &next)
            removeHeaderCaseInsensitive(named: "Content-Type", from: &next)
            removeHeaderCaseInsensitive(named: "Transfer-Encoding", from: &next)
        }
        removeHeaderCaseInsensitive(named: "Host", from: &next)
        return next
    }

    public static func expectedPositiveTotalBytes(from response: HTTPURLResponse) -> Int64? {
        if let rawLength = response.value(forHTTPHeaderField: "Content-Length")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = Int64(rawLength),
           parsed > 0 {
            return parsed
        }
        if response.expectedContentLength > 0 {
            return response.expectedContentLength
        }
        return nil
    }

    public static func deliverBufferedChunks(
        from data: Data,
        chunkSizeBytes: Int,
        onChunk: (Data) throws -> Void
    ) throws {
        let step = max(1, chunkSizeBytes)
        var offset = 0
        while offset < data.count {
            try Task.checkCancellation()
            let end = min(offset + step, data.count)
            let slice = Data(data.subdata(in: offset..<end))
            try onChunk(slice)
            offset = end
        }
    }

    public static func runSingleHop(
        request: URLRequest,
        baseConfiguration: URLSessionConfiguration,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPStreamHopOutcome {
        try Task.checkCancellation()

        let sessionConfig = (baseConfiguration.copy() as? URLSessionConfiguration)
            ?? URLSessionConfiguration.ephemeral
        sessionConfig.urlCache = nil
        sessionConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.httpCookieAcceptPolicy = .never
        sessionConfig.timeoutIntervalForRequest = options.stallTimeoutSeconds
        sessionConfig.timeoutIntervalForResource = options.resourceTimeoutSeconds

        let sanitizedRequest = sanitizedCredentialFreeRequest(
            from: request,
            stallTimeoutSeconds: options.stallTimeoutSeconds
        )
        let coordinator = SingleHopStreamDelegate(
            chunkSizeBytes: options.chunkSizeBytes,
            onResponse: onResponse,
            onChunk: onChunk
        )
        let session = URLSession(configuration: sessionConfig, delegate: coordinator, delegateQueue: nil)
        coordinator.bindSession(session)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                coordinator.start(with: sanitizedRequest, on: session, continuation: continuation)
            }
        } onCancel: {
            coordinator.cancelExternally()
        }
    }

    private static func removeHeaderCaseInsensitive(named targetName: String, from request: inout URLRequest) {
        guard let fields = request.allHTTPHeaderFields, !fields.isEmpty else { return }
        for key in fields.keys where key.caseInsensitiveCompare(targetName) == .orderedSame {
            request.setValue(nil, forHTTPHeaderField: key)
        }
    }

    private final class SingleHopStreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private enum Mode {
            case awaitingResponse
            case redirect(HTTPURLResponse)
            case streaming(HTTPURLResponse)
            case errorStatus(HTTPURLResponse, Data)
        }

        private struct State {
            var session: URLSession?
            var task: URLSessionDataTask?
            var continuation: CheckedContinuation<HTTPStreamHopOutcome, any Error>?
            var mode: Mode = .awaitingResponse
            var pendingBuffer = Data()
            var chunkFailure: (any Error)?
            var wasExternallyCancelled = false
            var isFinished = false
        }

        private let chunkSizeBytes: Int
        private let onResponse: @Sendable (HTTPURLResponse, Int64?) -> Void
        private let onChunk: @Sendable (Data) throws -> Void
        private let state = Mutex(State())

        init(
            chunkSizeBytes: Int,
            onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
            onChunk: @escaping @Sendable (Data) throws -> Void
        ) {
            self.chunkSizeBytes = max(1, chunkSizeBytes)
            self.onResponse = onResponse
            self.onChunk = onChunk
        }

        func bindSession(_ session: URLSession) {
            state.withLock { $0.session = session }
        }

        func start(
            with request: URLRequest,
            on session: URLSession,
            continuation: CheckedContinuation<HTTPStreamHopOutcome, any Error>
        ) {
            let shouldCancelImmediately = state.withLock { current -> Bool in
                if current.wasExternallyCancelled {
                    return true
                }
                current.continuation = continuation
                let dataTask = session.dataTask(with: request)
                current.task = dataTask
                return false
            }

            if shouldCancelImmediately {
                session.invalidateAndCancel()
                continuation.resume(throwing: CancellationError())
                return
            }

            let taskToResume = state.withLock { $0.task }
            taskToResume?.resume()
        }

        func cancelExternally() {
            let (cont, task, session) = state.withLock { current -> (
                CheckedContinuation<HTTPStreamHopOutcome, any Error>?,
                URLSessionDataTask?,
                URLSession?
            ) in
                current.wasExternallyCancelled = true
                current.isFinished = true
                current.pendingBuffer.removeAll(keepingCapacity: false)
                let cont = current.continuation
                current.continuation = nil
                return (cont, current.task, current.session)
            }
            task?.cancel()
            session?.invalidateAndCancel()
            cont?.resume(throwing: CancellationError())
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            state.withLock { current in
                if case .awaitingResponse = current.mode {
                    current.mode = .redirect(response)
                }
            }
            completionHandler(nil)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            guard let httpResponse = response as? HTTPURLResponse else {
                state.withLock { current in
                    current.chunkFailure = Failure.badResponse
                }
                completionHandler(.cancel)
                return
            }

            enum Action {
                case cancelForRedirect
                case startStreaming(Int64?)
                case collectErrorBody
                case cancelAlreadyFailed
            }

            let action = state.withLock { current -> Action in
                if current.wasExternallyCancelled || current.isFinished {
                    return .cancelAlreadyFailed
                }
                if case .redirect = current.mode {
                    return .cancelForRedirect
                }
                if HTTPStreamSingleHopRunner.isRedirectStatusCode(httpResponse.statusCode) {
                    current.mode = .redirect(httpResponse)
                    return .cancelForRedirect
                }
                if (200...299).contains(httpResponse.statusCode) {
                    current.mode = .streaming(httpResponse)
                    let total = HTTPStreamSingleHopRunner.expectedPositiveTotalBytes(from: httpResponse)
                    return .startStreaming(total)
                }
                current.mode = .errorStatus(httpResponse, Data())
                return .collectErrorBody
            }

            switch action {
            case .cancelForRedirect, .cancelAlreadyFailed:
                completionHandler(.cancel)
            case .startStreaming(let totalBytes):
                onResponse(httpResponse, totalBytes)
                completionHandler(.allow)
            case .collectErrorBody:
                completionHandler(.allow)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !data.isEmpty else { return }

            let chunksToEmit: [Data] = state.withLock { current in
                guard !current.wasExternallyCancelled,
                      !current.isFinished,
                      current.chunkFailure == nil else {
                    return []
                }

                switch current.mode {
                case .awaitingResponse, .redirect:
                    return []
                case .errorStatus(let resp, var errBuf):
                    let remaining = HTTPStreamSingleHopRunner.maxErrorBodyBytes - errBuf.count
                    if remaining > 0 {
                        errBuf.append(data.prefix(remaining))
                        current.mode = .errorStatus(resp, errBuf)
                    }
                    return []
                case .streaming:
                    current.pendingBuffer.append(data)
                    var slices: [Data] = []
                    while current.pendingBuffer.count >= chunkSizeBytes {
                        let chunk = Data(current.pendingBuffer.prefix(chunkSizeBytes))
                        current.pendingBuffer.removeFirst(chunkSizeBytes)
                        slices.append(chunk)
                    }
                    return slices
                }
            }

            for chunk in chunksToEmit {
                do {
                    try onChunk(chunk)
                } catch {
                    let taskToCancel = state.withLock { current -> URLSessionDataTask? in
                        if current.chunkFailure == nil {
                            current.chunkFailure = error
                        }
                        current.pendingBuffer.removeAll(keepingCapacity: false)
                        return current.task
                    }
                    taskToCancel?.cancel()
                    return
                }
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            enum Resolution {
                case alreadyResolved
                case throwError(any Error)
                case redirect(HTTPURLResponse)
                case finishStream(HTTPURLResponse, Data)
            }

            let resolution = state.withLock { current -> Resolution in
                guard !current.isFinished else {
                    return .alreadyResolved
                }
                current.isFinished = true
                let tailBuffer = current.pendingBuffer
                current.pendingBuffer = Data()

                if let chunkFailure = current.chunkFailure {
                    return .throwError(chunkFailure)
                }
                if current.wasExternallyCancelled {
                    return .throwError(CancellationError())
                }
                if case .redirect(let redirectResponse) = current.mode {
                    return .redirect(redirectResponse)
                }
                if let error {
                    return .throwError(error)
                }
                switch current.mode {
                case .redirect(let redirectResponse):
                    return .redirect(redirectResponse)
                case .errorStatus(let errResponse, let errBody):
                    return .throwError(HTTPStatusError(statusCode: errResponse.statusCode, body: errBody))
                case .streaming(let okResponse):
                    return .finishStream(okResponse, tailBuffer)
                case .awaitingResponse:
                    return .throwError(Failure.badResponse)
                }
            }

            session.finishTasksAndInvalidate()

            switch resolution {
            case .alreadyResolved:
                return
            case .throwError(let failure):
                let cont = state.withLock { current -> CheckedContinuation<HTTPStreamHopOutcome, any Error>? in
                    let c = current.continuation
                    current.continuation = nil
                    return c
                }
                cont?.resume(throwing: failure)
            case .redirect(let redirectResponse):
                let cont = state.withLock { current -> CheckedContinuation<HTTPStreamHopOutcome, any Error>? in
                    let c = current.continuation
                    current.continuation = nil
                    return c
                }
                cont?.resume(returning: .redirect(redirectResponse))
            case .finishStream(let okResponse, let tailBuffer):
                var tailFailure: (any Error)?
                if !tailBuffer.isEmpty {
                    do {
                        try onChunk(tailBuffer)
                    } catch {
                        tailFailure = error
                    }
                }
                let cont = state.withLock { current -> CheckedContinuation<HTTPStreamHopOutcome, any Error>? in
                    let c = current.continuation
                    current.continuation = nil
                    return c
                }
                if let tailFailure {
                    cont?.resume(throwing: tailFailure)
                } else {
                    cont?.resume(returning: .completed(okResponse))
                }
            }
        }
    }
}

/// 基于 `URLSession`（禁用共享缓存与自动 Cookie 存储）的默认传输实现。
/// 缓存由 `ChogumiData` 承担，令牌与网页 Cookie 由各请求显式附带。
public final class URLSessionHTTPTransport: HTTPTransport, HTTPFileDownloadTransport {
    private let redirectingSession: URLSession
    private let nonRedirectingSession: URLSession
    private let noRedirectDelegate: NoRedirectDelegate
    private let baseSessionConfiguration: URLSessionConfiguration

    public convenience init(
        requestTimeout: TimeInterval = NetworkConstants.requestTimeoutSeconds,
        resourceTimeout: TimeInterval = NetworkConstants.resourceTimeoutSeconds,
        maxConnectionsPerHost: Int = NetworkConstants.maxConnectionsPerHost,
        sessionConfigurers: [any NetworkSessionConfiguring] = []
    ) {
        self.init(
            configuration: NetworkTransportConfiguration(
                requestTimeout: requestTimeout,
                resourceTimeout: resourceTimeout,
                maxConnectionsPerHost: maxConnectionsPerHost
            ),
            sessionConfigurers: sessionConfigurers
        )
    }

    public init(
        configuration: NetworkTransportConfiguration,
        sessionConfigurers: [any NetworkSessionConfiguring] = []
    ) {
        let redirectingConfig = Self.makeSessionConfiguration(
            configuration: configuration,
            sessionConfigurers: sessionConfigurers
        )
        let nonRedirectingConfig = (redirectingConfig.copy() as? URLSessionConfiguration)
            ?? Self.makeSessionConfiguration(
                configuration: configuration,
                sessionConfigurers: sessionConfigurers
            )
        let baseCopy = (redirectingConfig.copy() as? URLSessionConfiguration)
            ?? Self.makeSessionConfiguration(
                configuration: configuration,
                sessionConfigurers: sessionConfigurers
            )
        let delegate = NoRedirectDelegate()
        self.noRedirectDelegate = delegate
        self.baseSessionConfiguration = baseCopy
        self.redirectingSession = URLSession(configuration: redirectingConfig)
        self.nonRedirectingSession = URLSession(
            configuration: nonRedirectingConfig,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    /// 构造带 Chogumi 统一基线（无共享缓存、禁自动 Cookie、超时与并发上限）的独立会话配置，
    /// 并按顺序应用注册的 `sessionConfigurers`。
    public static func makeSessionConfiguration(
        configuration: NetworkTransportConfiguration = NetworkTransportConfiguration(),
        sessionConfigurers: [any NetworkSessionConfiguring] = []
    ) -> URLSessionConfiguration {
        let baseConfig = URLSessionConfiguration.ephemeral
        baseConfig.urlCache = nil
        baseConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        baseConfig.httpShouldSetCookies = false
        baseConfig.httpCookieAcceptPolicy = .never
        baseConfig.httpMaximumConnectionsPerHost = configuration.maxConnectionsPerHost
        baseConfig.timeoutIntervalForRequest = configuration.requestTimeout
        baseConfig.timeoutIntervalForResource = configuration.resourceTimeout
        for configurer in sessionConfigurers {
            configurer.configure(baseConfig)
        }
        return baseConfig
    }

    internal var redirectingSessionConfiguration: URLSessionConfiguration {
        redirectingSession.configuration
    }

    internal var nonRedirectingSessionConfiguration: URLSessionConfiguration {
        nonRedirectingSession.configuration
    }

    deinit {
        redirectingSession.finishTasksAndInvalidate()
        nonRedirectingSession.finishTasksAndInvalidate()
    }

    public func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let session = followRedirects ? redirectingSession : nonRedirectingSession
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw Failure.badResponse
        }
        return (data, httpResponse)
    }

    public func download(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions = HTTPFileDownloadOptions(),
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse {
        var currentRequest = HTTPStreamSingleHopRunner.sanitizedCredentialFreeRequest(
            from: request,
            stallTimeoutSeconds: options.stallTimeoutSeconds
        )
        var redirectCount = 0

        while true {
            try Task.checkCancellation()
            let outcome = try await HTTPStreamSingleHopRunner.runSingleHop(
                request: currentRequest,
                baseConfiguration: baseSessionConfiguration,
                options: options,
                onResponse: onResponse,
                onChunk: onChunk
            )

            switch outcome {
            case .completed(let finalResponse):
                return finalResponse
            case .redirect(let redirectResponse):
                guard let currentURL = currentRequest.url,
                      let location = redirectResponse.value(forHTTPHeaderField: "Location")?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      !location.isEmpty,
                      let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL,
                      let scheme = nextURL.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else {
                    throw HTTPStatusError(statusCode: redirectResponse.statusCode)
                }

                redirectCount += 1
                if redirectCount > options.maxRedirects {
                    throw URLError(.httpTooManyRedirects, userInfo: [
                        NSURLErrorFailingURLErrorKey: nextURL,
                    ])
                }

                currentRequest = HTTPStreamSingleHopRunner.makeRedirectRequest(
                    from: currentRequest,
                    currentURL: currentURL,
                    targetURL: nextURL,
                    statusCode: redirectResponse.statusCode,
                    stallTimeoutSeconds: options.stallTimeoutSeconds
                )
            }
        }
    }
}
