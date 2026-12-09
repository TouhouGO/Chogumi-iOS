@testable import ChogumiNetwork
import ChogumiModel
import Foundation
import Network
import Synchronization
import XCTest

private final class LoopbackStubURLProtocol: URLProtocol {
    typealias Responder = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let responders = Mutex<[String: Responder]>([:])

    static func register(id: String, responder: @escaping Responder) {
        responders.withLock { $0[id] = responder }
    }

    static func unregister(id: String) {
        _ = responders.withLock { $0.removeValue(forKey: id) }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: "X-Test-Protocol-ID") != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let id = request.value(forHTTPHeaderField: "X-Test-Protocol-ID"),
              let responder = Self.responders.withLock({ $0[id] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (response, data) = try responder(request)
            if (300...399).contains(response.statusCode),
               let location = response.value(forHTTPHeaderField: "Location"),
               let baseURL = request.url,
               let redirectURL = URL(string: location, relativeTo: baseURL)?.absoluteURL {
                var redirectRequest = URLRequest(url: redirectURL)
                redirectRequest.httpMethod = request.httpMethod
                if let headers = request.allHTTPHeaderFields {
                    for (field, value) in headers {
                        if field.caseInsensitiveCompare("Authorization") == .orderedSame,
                           redirectURL.host != baseURL.host {
                            continue
                        }
                        redirectRequest.setValue(value, forHTTPHeaderField: field)
                    }
                }
                client?.urlProtocol(self, wasRedirectedTo: redirectRequest, redirectResponse: response)
            }
            // 当委托拒绝跳转（followRedirects == false）时，CFNetwork 需要继续收到原始 3xx 响应与结束回调。
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class HTTPTransportConfigurationTests: XCTestCase {
    func testDefaultURLSessionHTTPTransportBaselineConfiguration() {
        let defaultTransport = URLSessionHTTPTransport()
        for config in [
            defaultTransport.redirectingSessionConfiguration,
            defaultTransport.nonRedirectingSessionConfiguration,
        ] {
            XCTAssertNil(config.urlCache)
            XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertFalse(config.httpShouldSetCookies)
            XCTAssertEqual(config.httpCookieAcceptPolicy, .never)
            XCTAssertEqual(config.httpMaximumConnectionsPerHost, NetworkConstants.maxConnectionsPerHost)
            XCTAssertEqual(config.timeoutIntervalForRequest, NetworkConstants.requestTimeoutSeconds)
            XCTAssertEqual(config.timeoutIntervalForResource, NetworkConstants.resourceTimeoutSeconds)
            XCTAssertTrue(config.proxyConfigurations.isEmpty)
        }

        // 验证旧构造签名保持兼容并生效。
        let customTimeoutTransport = URLSessionHTTPTransport(
            requestTimeout: 25,
            resourceTimeout: 90,
            maxConnectionsPerHost: 4
        )
        for config in [
            customTimeoutTransport.redirectingSessionConfiguration,
            customTimeoutTransport.nonRedirectingSessionConfiguration,
        ] {
            XCTAssertEqual(config.timeoutIntervalForRequest, 25)
            XCTAssertEqual(config.timeoutIntervalForResource, 90)
            XCTAssertEqual(config.httpMaximumConnectionsPerHost, 4)
        }
    }

    func testSessionConfigurersApplyInOrderAndPropagateProxyConfigurationsToBothSessions() {
        let callOrder = Mutex<[String]>([])
        let proxyEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: 10808)
        let proxyConfig = ProxyConfiguration(httpCONNECTProxy: proxyEndpoint)

        let first = NetworkSessionCustomizer { config in
            callOrder.withLock { $0.append("proxy") }
            config.proxyConfigurations = [proxyConfig]
            config.waitsForConnectivity = false
        }
        let second = NetworkSessionCustomizer { config in
            callOrder.withLock { $0.append("connectivity") }
            config.waitsForConnectivity = true
        }

        let transportConfig = NetworkTransportConfiguration(
            requestTimeout: 12,
            resourceTimeout: 48,
            maxConnectionsPerHost: 6
        )
        let transport = URLSessionHTTPTransport(
            configuration: transportConfig,
            sessionConfigurers: [first, second]
        )

        XCTAssertEqual(callOrder.withLock { $0 }, ["proxy", "connectivity"])

        for config in [
            transport.redirectingSessionConfiguration,
            transport.nonRedirectingSessionConfiguration,
        ] {
            XCTAssertEqual(config.timeoutIntervalForRequest, 12)
            XCTAssertEqual(config.timeoutIntervalForResource, 48)
            XCTAssertEqual(config.httpMaximumConnectionsPerHost, 6)
            XCTAssertEqual(config.proxyConfigurations.count, 1)
            XCTAssertTrue(config.waitsForConnectivity)
            XCTAssertNil(config.urlCache)
            XCTAssertFalse(config.httpShouldSetCookies)
            XCTAssertEqual(config.httpCookieAcceptPolicy, .never)
        }
    }

    func testURLSessionHTTPTransportHonorsFollowRedirectsViaInjectedSessionConfigurer() async throws {
        let testID = UUID().uuidString
        let seenPaths = Mutex<[String]>([])
        LoopbackStubURLProtocol.register(id: testID) { request in
            let url = request.url!
            seenPaths.withLock { $0.append(url.path) }
            if url.path == "/start" {
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": "https://example.test/final"]
                )!
                return (response, Data())
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (response, Data("final-body".utf8))
        }
        defer { LoopbackStubURLProtocol.unregister(id: testID) }

        let protocolConfigurer = NetworkSessionCustomizer { config in
            config.protocolClasses = [LoopbackStubURLProtocol.self]
        }
        let factory = SystemNetworkTransportFactory(sessionConfigurers: [protocolConfigurer])
        let transport = factory.makeTransport()

        var request = URLRequest(url: URL(string: "https://example.test/start")!)
        request.setValue(testID, forHTTPHeaderField: "X-Test-Protocol-ID")

        // followRedirects == false 应停在 302 并保留 Location。
        let (noFollowData, noFollowResponse) = try await transport.perform(request, followRedirects: false)
        XCTAssertEqual(noFollowResponse.statusCode, 302)
        XCTAssertEqual(noFollowResponse.value(forHTTPHeaderField: "Location"), "https://example.test/final")
        XCTAssertTrue(noFollowData.isEmpty)
        XCTAssertEqual(seenPaths.withLock { $0 }, ["/start"])

        // followRedirects == true 应跟随到 /final。
        seenPaths.withLock { $0.removeAll() }
        let (followedData, followedResponse) = try await transport.perform(request, followRedirects: true)
        XCTAssertEqual(followedResponse.statusCode, 200)
        XCTAssertEqual(String(data: followedData, encoding: .utf8), "final-body")
        XCTAssertEqual(seenPaths.withLock { $0 }, ["/start", "/final"])
    }

    func testSystemNetworkTransportFactoryAppliesWrappersInOrderAndSupportsRoutedRedirectsWithAPIClient() async throws {
        final class TraceTransport: HTTPTransport {
            let tag: String
            let inner: any HTTPTransport
            let onEvent: @Sendable (String) -> Void

            init(tag: String, inner: any HTTPTransport, onEvent: @escaping @Sendable (String) -> Void) {
                self.tag = tag
                self.inner = inner
                self.onEvent = onEvent
            }

            func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
                onEvent("before:\(tag)")
                var mutated = request
                mutated.setValue(tag, forHTTPHeaderField: "X-Trace-\(tag)")
                let result = try await inner.perform(mutated, followRedirects: followRedirects)
                onEvent("after:\(tag)")
                return result
            }
        }

        // 模拟未来本机回环直连装饰器：在包装层逐跳处理重定向并跨主机剥离 Authorization，
        // 底层一律以 followRedirects == false 发往传输通道，上层 APIClient 零改动。
        final class HopByHopRoutedTransport: HTTPTransport {
            let inner: any HTTPTransport
            let onInnerFollowFlag: @Sendable (Bool) -> Void

            init(inner: any HTTPTransport, onInnerFollowFlag: @escaping @Sendable (Bool) -> Void) {
                self.inner = inner
                self.onInnerFollowFlag = onInnerFollowFlag
            }

            func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
                var current = request
                for _ in 0..<5 {
                    onInnerFollowFlag(false)
                    let (data, response) = try await inner.perform(current, followRedirects: false)
                    guard followRedirects,
                          (300...399).contains(response.statusCode),
                          let location = response.value(forHTTPHeaderField: "Location"),
                          let baseURL = current.url,
                          let nextURL = URL(string: location, relativeTo: baseURL)?.absoluteURL else {
                        return (data, response)
                    }
                    var nextRequest = current
                    nextRequest.url = nextURL
                    if nextURL.host != baseURL.host {
                        nextRequest.setValue(nil, forHTTPHeaderField: "Authorization")
                    }
                    current = nextRequest
                }
                throw Failure.badResponse
            }
        }

        let testID = UUID().uuidString
        let recordedAuthHeaders = Mutex<[String?]>([])
        let recordedTraceHeaders = Mutex<[(String?, String?)]>([])

        LoopbackStubURLProtocol.register(id: testID) { request in
            let url = request.url!
            recordedAuthHeaders.withLock { $0.append(request.value(forHTTPHeaderField: "Authorization")) }
            recordedTraceHeaders.withLock {
                $0.append((
                    request.value(forHTTPHeaderField: "X-Trace-inner"),
                    request.value(forHTTPHeaderField: "X-Trace-outer")
                ))
            }
            if url.host == "api.bgm.tv" {
                let redirect = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": "https://cdn.example.test/payload.json"]
                )!
                return (redirect, Data())
            }
            let ok = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (ok, Data(#"{"ok":true}"#.utf8))
        }
        defer { LoopbackStubURLProtocol.unregister(id: testID) }

        final class Box<Element: Sendable>: Sendable {
            private let storage = Mutex<[Element]>([])
            func append(_ element: Element) { storage.withLock { $0.append(element) } }
            var values: [Element] { storage.withLock { $0 } }
        }
        let events = Box<String>()
        let followFlags = Box<Bool>()

        let factory = SystemNetworkTransportFactory(
            sessionConfigurers: [
                NetworkSessionCustomizer { config in
                    config.protocolClasses = [LoopbackStubURLProtocol.self]
                },
            ],
            transportWrappers: [
                HTTPTransportWrapper { TraceTransport(tag: "inner", inner: $0) { events.append($0) } },
                HTTPTransportWrapper { HopByHopRoutedTransport(inner: $0) { followFlags.append($0) } },
                HTTPTransportWrapper { TraceTransport(tag: "outer", inner: $0) { events.append($0) } },
            ]
        )

        struct Payload: Decodable, Equatable, Sendable { let ok: Bool }
        let client = APIClient(
            transport: factory.makeTransport(),
            userAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0")
        )
        let decoded: Payload = try await client.send(
            APIRequest(
                url: URL(string: "https://api.bgm.tv/v0/test")!,
                headers: ["X-Test-Protocol-ID": testID],
                accessToken: "secret-token"
            )
        )

        XCTAssertEqual(decoded, Payload(ok: true))
        XCTAssertEqual(followFlags.values, [false, false])
        // 第一跳带令牌，跨主机跳到 cdn.example.test 后令牌已被剥离。
        XCTAssertEqual(recordedAuthHeaders.withLock { $0 }, ["Bearer secret-token", nil])
        XCTAssertEqual(recordedTraceHeaders.withLock { $0 }.count, 2)
        for pair in recordedTraceHeaders.withLock({ $0 }) {
            XCTAssertEqual(pair.0, "inner")
            XCTAssertEqual(pair.1, "outer")
        }
        XCTAssertEqual(
            events.values,
            ["before:outer", "before:inner", "after:inner", "before:inner", "after:inner", "after:outer"]
        )
    }
}
