import ChogumiModel
@testable import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private final class StreamStubURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, [Data])

    private static let handlers = Mutex<[String: Handler]>([:])

    static func register(id: String, handler: @escaping Handler) {
        handlers.withLock { $0[id] = handler }
    }

    static func unregister(id: String) {
        _ = handlers.withLock { $0.removeValue(forKey: id) }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: "X-Release-Stream-Test-ID") != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let id = request.value(forHTTPHeaderField: "X-Release-Stream-Test-ID"),
              let handler = Self.handlers.withLock({ $0[id] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        do {
            let (response, chunks) = try handler(request)
            if (300...399).contains(response.statusCode),
               let location = response.value(forHTTPHeaderField: "Location"),
               let baseURL = request.url,
               let redirectURL = URL(string: location, relativeTo: baseURL)?.absoluteURL {
                var redirectReq = URLRequest(url: redirectURL)
                redirectReq.httpMethod = request.httpMethod
                if let idHeader = request.value(forHTTPHeaderField: "X-Release-Stream-Test-ID") {
                    redirectReq.setValue(idHeader, forHTTPHeaderField: "X-Release-Stream-Test-ID")
                }
                client?.urlProtocol(self, wasRedirectedTo: redirectReq, redirectResponse: response)
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in chunks {
                client?.urlProtocol(self, didLoad: chunk)
            }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class ReleaseAPITests: XCTestCase {
    private static let releaseEndpoints = ReleaseEndpoints(repository: "project-owner/ios-releases")!

    private let sampleSha = "02f72a901c4e2114d38bdc59c7e28b2d0c7ea54f888878d47e95bc77526df2f2"

    func testReleaseEndpointsUsesExplicitRepositoryAndRejectsInvalidBundleConfig() {
        let defaults = Self.releaseEndpoints
        XCTAssertEqual(defaults.repository, "project-owner/ios-releases")
        XCTAssertEqual(
            defaults.latestManifestURL.absoluteString,
            "https://github.com/project-owner/ios-releases/releases/latest/download/release.json"
        )
        XCTAssertEqual(
            defaults.recentReleasesURL.absoluteString,
            "https://api.github.com/repos/project-owner/ios-releases/releases?per_page=10"
        )
        XCTAssertEqual(
            defaults.releaseByTagURL(versionName: "0.2.0").absoluteString,
            "https://api.github.com/repos/project-owner/ios-releases/releases/tags/v0.2.0"
        )
        XCTAssertEqual(
            defaults.assetDownloadURL(tagOrVersion: "0.2.0", fileName: "Chogumi-0.2.0-Release-unsigned.ipa").absoluteString,
            "https://github.com/project-owner/ios-releases/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa"
        )

        XCTAssertEqual(
            ReleaseEndpoints.resolveRepository(from: ["ChogumiReleaseRepository": "TouhouGO/Chogumi-Release"]),
            "TouhouGO/Chogumi-Release"
        )
        XCTAssertEqual(
            ReleaseEndpoints.fromBundleInfoDictionary(["ChogumiReleaseRepository": "TouhouGO/Chogumi-Release"])?.repository,
            "TouhouGO/Chogumi-Release"
        )
        XCTAssertEqual(
            ReleaseEndpoints.fromBundleInfoDictionary(["ChogumiReleaseRepository": "$(CHOGUMI_RELEASE_REPOSITORY)"])?.repository,
            nil
        )
        XCTAssertEqual(
            ReleaseEndpoints.resolveRepository(from: ["ChogumiUpdateRepository": "TouhouGO/Chogumi-Custom"]),
            "TouhouGO/Chogumi-Custom"
        )
        XCTAssertEqual(
            ReleaseEndpoints.resolveRepository(from: ["ChogumiUpdateRepository": "../bad/path"]),
            nil
        )
        XCTAssertNil(ReleaseEndpoints.validated(repository: "single-segment"))
        XCTAssertNil(ReleaseEndpoints.validated(repository: "owner/.."))
    }

    func testReleaseManifestStrictJSONDecodingAndReleaseOfValidation() throws {
        // 对齐 formal_release.py 真实产出的 release.json 结构
        let validJSON = """
        {
          "bundleId": "io.github.touhougo.chogumi",
          "versionName": "0.2.0",
          "versionCode": 200,
          "sourceCommit": "749a4b951d6b2cff2d6c852f7dbd9636ce483814",
          "sha256": {
            "Chogumi-0.2.0-Release-unsigned.ipa": "\(sampleSha.uppercased())",
            "notes.txt": "\(String(repeating: "0", count: 64))"
          }
        }
        """
        let dto = try JSONDecoder().decode(ReleaseManifestDTO.self, from: Data(validJSON.utf8))
        let release = try ReleaseAPI.releaseOf(manifest: dto, endpoints: Self.releaseEndpoints)
        XCTAssertEqual(release.versionName, "0.2.0")
        XCTAssertEqual(release.versionCode, 200)
        XCTAssertEqual(release.ipaFileName, "Chogumi-0.2.0-Release-unsigned.ipa")
        XCTAssertEqual(release.sha256, sampleSha)
        XCTAssertEqual(
            release.ipaURL.absoluteString,
            "https://github.com/project-owner/ios-releases/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa"
        )

        // 布尔 versionCode 必须被 JSONDecoder 强类型拒绝（防 NSNumber is Bool 陷阱）
        let boolCodeJSON = #"{"versionName":"0.2.0","versionCode":true,"sha256":{"a.ipa":"\#(sampleSha)"}}"#
        XCTAssertThrowsError(try JSONDecoder().decode(ReleaseManifestDTO.self, from: Data(boolCodeJSON.utf8)))

        // 非法 manifest 组合均须抛 Failure.badResponse
        let invalidManifests: [ReleaseManifestDTO] = [
            ReleaseManifestDTO(versionName: "", versionCode: 200, sha256: ["a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "../0.2.0", versionCode: 200, sha256: ["a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 0, sha256: ["a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: -5, sha256: ["a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: ["mapping.txt": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: ["a.ipa": sampleSha, "b.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: ["sub/a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: ["sub\\a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: ["..a.ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: [".ipa": sampleSha]),
            ReleaseManifestDTO(versionName: "0.2.0", versionCode: 200, sha256: ["a.ipa": "not-hex"]),
        ]

        for bad in invalidManifests {
            XCTAssertThrowsError(try ReleaseAPI.releaseOf(manifest: bad, endpoints: Self.releaseEndpoints)) { error in
                XCTAssertEqual(error as? Failure, .badResponse)
            }
        }
    }

    func testStableAndPrereleaseFetchCredentialIsolationAndNo5xxRetry() async throws {
        let sha = sampleSha
        let ipaName = "Chogumi-0.3.0-Release-unsigned.ipa"
        let customAssetURL = "https://objects.githubusercontent.com/release-asset/\(ipaName)"
        let preManifestURL = "https://github.com/project-owner/ios-releases/releases/download/v0.3.0/release.json"

        let transport = StubHTTPTransport { request, _, _ in
            // 严禁携带任何 bgm.tv 鉴权头或 Cookie
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertFalse(request.httpShouldHandleCookies)

            let url = request.url!
            switch url.absoluteString {
            case "https://github.com/project-owner/ios-releases/releases/latest/download/release.json":
                let body = #"{"versionName":"0.2.0","versionCode":200,"sha256":{"Chogumi-0.2.0-Release-unsigned.ipa":"\#(sha)"}}"#
                return (
                    Data(body.utf8),
                    StubHTTPTransport.response(
                        url: url,
                        status: 200,
                        headers: ["Content-Type": "application/octet-stream"]
                    )
                )
            case "https://api.github.com/repos/project-owner/ios-releases/releases/tags/v0.2.0":
                let body = ###"{"body":"## 正式版\r\n* 修复问题"}"###
                return (Data(body.utf8), StubHTTPTransport.response(url: url, status: 200))
            case "https://api.github.com/repos/project-owner/ios-releases/releases?per_page=10":
                let listJSON = """
                [
                  {"draft": true, "prerelease": true, "body": "草稿", "assets": [{"name": "release.json", "browser_download_url": "https://example.invalid/draft.json"}]},
                  {"draft": false, "prerelease": true, "body": "缺清单", "assets": [{"name": "notes.txt", "browser_download_url": "https://example.invalid/notes.txt"}]},
                  {
                    "tag_name": "v0.3.0",
                    "draft": false,
                    "prerelease": true,
                    "body": "## 抢先版\\n+ 新增预发布通道",
                    "assets": [
                      {"name": "release.json", "browser_download_url": "\(preManifestURL)"},
                      {"name": "\(ipaName)", "browser_download_url": "\(customAssetURL)"}
                    ]
                  }
                ]
                """
                return (Data(listJSON.utf8), StubHTTPTransport.response(url: url, status: 200))
            case preManifestURL:
                let body = #"{"versionName":"0.3.0","versionCode":300,"sha256":{"\#(ipaName)":"\#(sha)"}}"#
                return (Data(body.utf8), StubHTTPTransport.response(url: url, status: 200))
            default:
                return (Data(), StubHTTPTransport.response(url: url, status: 504))
            }
        }

        let api = ReleaseAPI(transport: transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 })

        // 1) 正式版通道：先只请求 latest release.json，按需补拉说明
        let stable = try await api.fetchLatestRelease(includePrerelease: false)
        XCTAssertEqual(stable.versionName, "0.2.0")
        XCTAssertFalse(stable.isPrerelease)
        XCTAssertFalse(stable.notesKnown)
        XCTAssertNil(stable.notes)
        XCTAssertEqual(transport.recordedRequests.count, 1)

        let stableWithNotes = try await api.resolveReleaseNotes(for: stable)
        XCTAssertEqual(stableWithNotes.notes, "正式版\n- 修复问题")
        XCTAssertTrue(stableWithNotes.notesKnown)
        XCTAssertEqual(transport.recordedRequests.count, 2)

        // 2) 预发布通道：跳过草稿与缺清单条目，优先使用资产 browser_download_url，且 resolveReleaseNotes 零额外请求
        let prerelease = try await api.fetchLatestRelease(includePrerelease: true)
        XCTAssertEqual(prerelease.versionName, "0.3.0")
        XCTAssertEqual(prerelease.versionCode, 300)
        XCTAssertTrue(prerelease.isPrerelease)
        XCTAssertTrue(prerelease.notesKnown)
        XCTAssertEqual(prerelease.notes, "抢先版\n- 新增预发布通道")
        XCTAssertEqual(prerelease.ipaURL.absoluteString, customAssetURL)
        let reqCountBefore = transport.recordedRequests.count
        let resolvedAgain = try await api.resolveReleaseNotes(for: prerelease)
        XCTAssertEqual(resolvedAgain, prerelease)
        XCTAssertEqual(transport.recordedRequests.count, reqCountBefore)

        // 3) GitHub 504 网关超时不重试
        let gateway504Transport = StubHTTPTransport { req, _, _ in
            (Data(), StubHTTPTransport.response(url: req.url!, status: 504))
        }
        let api504 = ReleaseAPI(transport: gateway504Transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 })
        do {
            _ = try await api504.fetchLatestRelease(includePrerelease: false)
            XCTFail("Expected HTTPStatusError(504)")
        } catch let statusError as HTTPStatusError {
            XCTAssertEqual(statusError.statusCode, 504)
            XCTAssertEqual(try FailureMapper.toFailure(statusError), .http(status: 504))
        }
        XCTAssertEqual(gateway504Transport.recordedRequests.count, 1)
    }

    func testURLSessionHTTPTransportStreams64KBChunksStripsAuthAndCapsRedirectsAt10() async throws {
        let testID = UUID().uuidString
        let totalSize = 200 * 1024
        let payload = Data((0..<totalSize).map { UInt8($0 & 0xFF) })

        let seenAuthAndCookies = Mutex<[(String?, String?)]>([])

        StreamStubURLProtocol.register(id: testID) { request in
            seenAuthAndCookies.withLock {
                $0.append((
                    request.value(forHTTPHeaderField: "Authorization"),
                    request.value(forHTTPHeaderField: "Cookie")
                ))
            }
            let url = request.url!
            if url.path == "/redirect-start" {
                let redirect = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": "https://cdn.example.test/package.ipa"]
                )!
                return (redirect, [])
            }
            if url.path.hasPrefix("/loop/") {
                let step = (Int(url.lastPathComponent) ?? 0) + 1
                let redirect = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": "https://cdn.example.test/loop/\(step)"]
                )!
                return (redirect, [])
            }
            let ok = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "\(totalSize)"]
            )!
            // 故意以非对齐碎片吐出，验证传输层重整为 <= 64 KB 标准分块
            let part1 = payload.subdata(in: 0..<(20 * 1024))
            let part2 = payload.subdata(in: (20 * 1024)..<(150 * 1024))
            let part3 = payload.subdata(in: (150 * 1024)..<totalSize)
            return (ok, [part1, part2, part3])
        }
        defer { StreamStubURLProtocol.unregister(id: testID) }

        let transport = URLSessionHTTPTransport(
            sessionConfigurers: [
                NetworkSessionCustomizer { config in
                    config.protocolClasses = [StreamStubURLProtocol.self]
                },
            ]
        )

        var req = URLRequest(url: URL(string: "https://github.example.test/redirect-start")!)
        req.setValue(testID, forHTTPHeaderField: "X-Release-Stream-Test-ID")
        req.setValue("Bearer leaked-bgm-token", forHTTPHeaderField: "Authorization")
        req.setValue("chii_sid=leaked", forHTTPHeaderField: "Cookie")

        let observedTotal = Mutex<Int64?>(nil)
        let chunkSizes = Mutex<[Int]>([])
        let assembled = Mutex(Data())

        let finalResp = try await transport.download(
            req,
            options: HTTPFileDownloadOptions(),
            onResponse: { _, total in
                observedTotal.withLock { $0 = total }
            },
            onChunk: { chunk in
                chunkSizes.withLock { $0.append(chunk.count) }
                assembled.withLock { $0.append(chunk) }
            }
        )

        XCTAssertEqual(finalResp.statusCode, 200)
        XCTAssertEqual(observedTotal.withLock { $0 }, Int64(totalSize))
        XCTAssertEqual(chunkSizes.withLock { $0 }, [65_536, 65_536, 65_536, 8_192])
        XCTAssertEqual(assembled.withLock { $0 }, payload)
        for pair in seenAuthAndCookies.withLock({ $0 }) {
            XCTAssertNil(pair.0)
            XCTAssertNil(pair.1)
        }

        // 超过 10 跳重定向必须抛 URLError.httpTooManyRedirects
        var loopReq = URLRequest(url: URL(string: "https://cdn.example.test/loop/0")!)
        loopReq.setValue(testID, forHTTPHeaderField: "X-Release-Stream-Test-ID")
        do {
            _ = try await transport.download(loopReq, options: HTTPFileDownloadOptions(), onResponse: { _, _ in }, onChunk: { _ in })
            XCTFail("Expected tooManyRedirects")
        } catch let urlError as URLError {
            XCTAssertEqual(urlError.code, .httpTooManyRedirects)
        }
    }
}
