import ChogumiModel
import ChogumiNetwork
@testable import ChogumiNetRoute
import Foundation
import Network
import Synchronization
import XCTest

private final class StreamStubSingleHopExecutor: SingleHopHTTPExecutor {
    typealias Handler = @Sendable (URLRequest, TimeInterval?) async throws -> (Data, HTTPURLResponse)

    private struct State {
        var requests: [URLRequest] = []
        var invalidatedCount = 0
        var handler: Handler
    }

    private let state: Mutex<State>

    init(handler: @escaping Handler) {
        self.state = Mutex(State(handler: handler))
    }

    var recordedRequests: [URLRequest] {
        state.withLock { $0.requests }
    }

    var invalidatedCount: Int {
        state.withLock { $0.invalidatedCount }
    }

    func executeSingleHop(_ request: URLRequest, timeoutSeconds: TimeInterval?) async throws -> (Data, HTTPURLResponse) {
        let currentHandler = state.withLock { current -> Handler in
            current.requests.append(request)
            return current.handler
        }
        return try await currentHandler(request, timeoutSeconds)
    }

    func finishTasksAndInvalidate() {
        state.withLock { $0.invalidatedCount += 1 }
    }
}

private final class UncalledDirectECHEngine: DirectECHEngine {
    private let callCount = Mutex(0)

    var recordedCallCount: Int {
        callCount.withLock { $0 }
    }

    func start(initialECHBase64: String?, onECHConfig: @escaping @Sendable (String) -> Void) throws {}

    func roundTrip(_ request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        callCount.withLock { $0 += 1 }
        throw URLError(.cannotConnectToHost)
    }

    func resetNetwork() {}
    func stop() {}
}

private final class DownloadAsyncGate: Sendable {
    private struct State {
        var enteredContinuation: CheckedContinuation<Void, Never>?
        var releaseContinuation: CheckedContinuation<Void, Never>?
        var didEnter = false
        var didRelease = false
    }

    private let state = Mutex(State())

    func enterAndWait() async {
        let entered = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.didEnter = true
            let cont = current.enteredContinuation
            current.enteredContinuation = nil
            return cont
        }
        entered?.resume()

        await withCheckedContinuation { continuation in
            let released = state.withLock { current -> Bool in
                if current.didRelease { return true }
                current.releaseContinuation = continuation
                return false
            }
            if released {
                continuation.resume()
            }
        }
    }

    func waitUntilEntered() async {
        await withCheckedContinuation { continuation in
            let entered = state.withLock { current -> Bool in
                if current.didEnter { return true }
                current.enteredContinuation = continuation
                return false
            }
            if entered {
                continuation.resume()
            }
        }
    }

    func release() {
        let cont = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.didRelease = true
            let saved = current.releaseContinuation
            current.releaseContinuation = nil
            return saved
        }
        cont?.resume()
    }
}

final class RoutingFileDownloadTests: XCTestCase {
    private static func makeHTTPResponse(
        url: URL,
        statusCode: Int,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }

    func testGitHubDownloadUsesFallbackSystemUnderSystemDirectAndDirectUnavailableWhileStrippingCredentials() async throws {
        let payload = Data((0..<150_000).map { UInt8($0 & 0xFF) })
        let githubURL = URL(string: "https://github.com/TouhouGO/Chogumi-iOS-Dev/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!
        let cdnURL = URL(string: "https://objects.githubusercontent.com/github-production-release-asset/Chogumi-0.2.0-Release-unsigned.ipa")!

        let systemExecutor = StreamStubSingleHopExecutor { request, _ in
            let url = try XCTUnwrap(request.url)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertFalse(request.httpShouldHandleCookies)

            if url == githubURL {
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 302,
                        headers: ["Location": cdnURL.absoluteString]
                    )
                )
            }
            return (
                payload,
                Self.makeHTTPResponse(
                    url: url,
                    statusCode: 200,
                    headers: ["Content-Length": "\(payload.count)"]
                )
            )
        }
        let directEngine = UncalledDirectECHEngine()

        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { _, _, _ in systemExecutor }
        )

        let options = HTTPFileDownloadOptions(chunkSizeBytes: 32 * 1024, maxRedirects: 10)
        for strategy: ActiveRouteStrategy in [
            .system,
            .direct(engine: directEngine),
            .directUnavailable(reason: "ECH 暂不可用"),
        ] {
            transport.applyStrategy(strategy)
            var request = URLRequest(url: githubURL)
            request.setValue("Bearer leaked-token", forHTTPHeaderField: "Authorization")
            request.setValue("chii_auth=leaked", forHTTPHeaderField: "Cookie")
            request.httpShouldHandleCookies = true

            let observedTotals = Mutex<[Int64?]>([])
            let chunkSizes = Mutex<[Int]>([])
            let assembled = Mutex(Data())

            let factoryDownload = transport.makeFileDownloadTransport()
            let response = try await factoryDownload.download(
                request,
                options: options,
                onResponse: { _, total in
                    observedTotals.withLock { $0.append(total) }
                },
                onChunk: { chunk in
                    chunkSizes.withLock { $0.append(chunk.count) }
                    assembled.withLock { $0.append(chunk) }
                }
            )

            XCTAssertEqual(response.statusCode, 200)
            XCTAssertEqual(observedTotals.withLock { $0 }, [Int64(payload.count)])
            XCTAssertEqual(assembled.withLock { $0 }, payload)
            XCTAssertTrue(chunkSizes.withLock { $0 }.allSatisfy { $0 <= 32 * 1024 })
            XCTAssertGreaterThan(chunkSizes.withLock { $0.count }, 4)
        }

        XCTAssertEqual(directEngine.recordedCallCount, 0)
        XCTAssertEqual(systemExecutor.recordedRequests.count, 6)
    }

    func testProxyDownloadHoldsExecutorLeaseAcrossRedirectUntilCompletionAndProxyUnavailableFailsClosed() async throws {
        let githubURL = URL(string: "https://github.com/TouhouGO/Chogumi-iOS-Dev/releases/download/v0.2.0/Chogumi.ipa")!
        let cdnURL = URL(string: "https://objects.githubusercontent.com/release-asset/Chogumi.ipa")!
        let payload = Data("ipa-binary-content".utf8)
        let hop1Gate = DownloadAsyncGate()

        let systemExecutor = StreamStubSingleHopExecutor { request, _ in
            (Data("system-body".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let proxyExecutor = StreamStubSingleHopExecutor { request, _ in
            let url = try XCTUnwrap(request.url)
            if url == githubURL {
                await hop1Gate.enterAndWait()
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 302,
                        headers: ["Location": cdnURL.absoluteString]
                    )
                )
            }
            return (
                payload,
                Self.makeHTTPResponse(
                    url: url,
                    statusCode: 200,
                    headers: ["Content-Length": "\(payload.count)"]
                )
            )
        }

        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { proxyConfig, _, _ in
                proxyConfig == nil ? systemExecutor : proxyExecutor
            }
        )

        let proxy = ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080)
        let proxyConfiguration = try XCTUnwrap(ProxyConfigurationBuilder.makeConfiguration(for: proxy))
        transport.applyStrategy(.proxy(config: proxy, configuration: proxyConfiguration))

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiNetRouteDownload-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let destURL = tempDir.appending(path: "Chogumi.ipa", directoryHint: .notDirectory)

        let downloadTask = Task {
            try await transport.downloadToFile(
                URLRequest(url: githubURL),
                destinationURL: destURL,
                options: HTTPFileDownloadOptions(chunkSizeBytes: 5)
            )
        }

        await hop1Gate.waitUntilEntered()

        // 在第 1 跳未返回前切回系统线路：在途下载必须继续走完代理会话，且旧代理会话暂不失效。
        transport.applyStrategy(.system)
        XCTAssertEqual(proxyExecutor.invalidatedCount, 0)

        hop1Gate.release()
        let finalResponse = try await downloadTask.value
        XCTAssertEqual(finalResponse.statusCode, 200)
        XCTAssertEqual(try Data(contentsOf: destURL), payload)
        XCTAssertEqual(proxyExecutor.recordedRequests.map { $0.url }, [githubURL, cdnURL])
        XCTAssertEqual(proxyExecutor.invalidatedCount, 1)
        XCTAssertEqual(systemExecutor.recordedRequests.count, 0)

        // proxyUnavailable 必须立即失败，绝不静默回退到系统会话。
        transport.applyStrategy(.proxyUnavailable)
        let failDestURL = tempDir.appending(path: "ShouldNotExist.ipa", directoryHint: .notDirectory)
        do {
            _ = try await transport.downloadToFile(URLRequest(url: githubURL), destinationURL: failDestURL)
            XCTFail("Expected URLError.cannotConnectToHost under proxyUnavailable")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotConnectToHost)
        }
        XCTAssertEqual(systemExecutor.recordedRequests.count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: failDestURL.path(percentEncoded: false)))
    }

    @MainActor
    func testRedirectLimitHttp504CleanupAndNetRouteControllerExposesFileDownloadTransport() async throws {
        let loopURL = URL(string: "https://github.com/TouhouGO/Chogumi-iOS-Dev/releases/download/v0.2.0/loop.ipa")!
        let gatewayTimeoutURL = URL(string: "https://objects.githubusercontent.com/timeout.ipa")!

        let executor = StreamStubSingleHopExecutor { request, _ in
            let url = try XCTUnwrap(request.url)
            if url == gatewayTimeoutURL {
                return (Data("gateway timeout".utf8), Self.makeHTTPResponse(url: url, statusCode: 504))
            }
            return (
                Data(),
                Self.makeHTTPResponse(
                    url: url,
                    statusCode: 302,
                    headers: ["Location": loopURL.absoluteString]
                )
            )
        }

        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { _, _, _ in executor }
        )
        let controller = NetRouteController(
            configStore: InMemoryNetRouteConfigStore(),
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: UncalledDirectECHEngine(),
            transport: transport,
            autoBootstrap: false
        )

        do {
            _ = try await controller.fileDownloadTransport.download(
                URLRequest(url: loopURL),
                options: HTTPFileDownloadOptions(maxRedirects: 10),
                onResponse: { _, _ in },
                onChunk: { _ in }
            )
            XCTFail("Expected URLError.httpTooManyRedirects")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .httpTooManyRedirects)
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiNetRoute504-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let destURL = tempDir.appending(path: "timeout.ipa", directoryHint: .notDirectory)

        let chunkCount = Mutex(0)
        do {
            _ = try await controller.fileDownloadTransport.downloadToFile(
                URLRequest(url: gatewayTimeoutURL),
                destinationURL: destURL,
                onProgress: { _, _ in
                    chunkCount.withLock { $0 += 1 }
                }
            )
            XCTFail("Expected HTTPStatusError(504)")
        } catch let error as HTTPStatusError {
            XCTAssertEqual(error.statusCode, 504)
        }
        XCTAssertEqual(chunkCount.withLock { $0 }, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destURL.path(percentEncoded: false)))
    }
}
