import ChogumiModel
import Foundation

/// `tools/release/formal_release.py` 产出的 `release.json` 客户端契约传输模型。
public struct ReleaseManifestDTO: Decodable, Sendable, Equatable {
    public let bundleId: String?
    public let versionName: String
    public let versionCode: Int
    public let sourceCommit: String?
    public let sha256: [String: String]

    public init(
        bundleId: String? = nil,
        versionName: String,
        versionCode: Int,
        sourceCommit: String? = nil,
        sha256: [String: String] = [:]
    ) {
        self.bundleId = bundleId
        self.versionName = versionName
        self.versionCode = versionCode
        self.sourceCommit = sourceCommit
        self.sha256 = sha256
    }

    private enum CodingKeys: String, CodingKey {
        case bundleId
        case versionName
        case versionCode
        case sourceCommit
        case sha256
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.bundleId = try container.decodeIfPresent(String.self, forKey: .bundleId)
        self.versionName = try container.decode(String.self, forKey: .versionName)
        self.versionCode = try container.decode(Int.self, forKey: .versionCode)
        self.sourceCommit = try container.decodeIfPresent(String.self, forKey: .sourceCommit)
        self.sha256 = try container.decodeIfPresent([String: String].self, forKey: .sha256) ?? [:]
    }
}

/// GitHub Release 单个附件元数据。
public struct GitHubReleaseAssetDTO: Decodable, Sendable, Equatable {
    public let name: String
    public let browserDownloadURL: String

    public init(name: String, browserDownloadURL: String) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

/// GitHub Release 接口返回的版本元数据。
public struct GitHubReleaseDTO: Decodable, Sendable, Equatable {
    public let tagName: String?
    public let body: String?
    public let prerelease: Bool
    public let draft: Bool
    public let assets: [GitHubReleaseAssetDTO]

    public init(
        tagName: String? = nil,
        body: String? = nil,
        prerelease: Bool = false,
        draft: Bool = false,
        assets: [GitHubReleaseAssetDTO] = []
    ) {
        self.tagName = tagName
        self.body = body
        self.prerelease = prerelease
        self.draft = draft
        self.assets = assets
    }

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case prerelease
        case draft
        case assets
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tagName = try container.decodeIfPresent(String.self, forKey: .tagName)
        self.body = try container.decodeIfPresent(String.self, forKey: .body)
        self.prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        self.draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        self.assets = try container.decodeIfPresent([GitHubReleaseAssetDTO].self, forKey: .assets) ?? []
    }
}

/// GitHub Release 检查更新与流式安装包下载客户端：
/// - 绝不附带 bgm.tv 会话令牌或 Cookie；
/// - `release.json` 经 GitHub 302 跳转返回 `application/octet-stream`，统一用 `JSONDecoder` 强类型解码；
/// - 5xx 服务端错误按设计不重试，仅网络瞬断对只读元数据请求做有限退避重试。
public final class ReleaseAPI: Sendable {
    private static let githubAcceptHeader = "application/vnd.github+json"

    public let endpoints: ReleaseEndpoints
    private let transport: any HTTPTransport
    private let downloadTransport: any HTTPFileDownloadTransport
    private let userAgent: String
    private let sleepMillis: @Sendable (UInt64) async throws -> Void
    private let jitterMillis: @Sendable () -> UInt64

    public init(
        transport: any HTTPTransport,
        downloadTransport: (any HTTPFileDownloadTransport)? = nil,
        endpoints: ReleaseEndpoints,
        userAgent: String = NetworkConstants.apiUserAgent(appVersion: "0.1.0"),
        sleepMillis: @escaping @Sendable (UInt64) async throws -> Void = {
            try await Task.sleep(for: .milliseconds($0))
        },
        jitterMillis: @escaping @Sendable () -> UInt64 = {
            UInt64.random(in: 0..<NetworkConstants.readRetryJitterMillis)
        }
    ) {
        self.transport = transport
        if let downloadTransport {
            self.downloadTransport = downloadTransport
        } else if let castTransport = transport as? any HTTPFileDownloadTransport {
            self.downloadTransport = castTransport
        } else {
            self.downloadTransport = TransportBackedDownloadAdapter(transport: transport)
        }
        self.endpoints = endpoints
        self.userAgent = userAgent
        self.sleepMillis = sleepMillis
        self.jitterMillis = jitterMillis
    }

    /// 按更新通道获取远端最新版本：
    /// - `includePrerelease == false`：请求 `releases/latest/download/release.json`（`notesKnown = false`，仅在需要提示时再补拉说明）；
    /// - `includePrerelease == true`：请求 `releases?per_page=10`，取首个含有效 `release.json` 资产的已发布版本（说明随列表一并解析，`notesKnown = true`）。
    public func fetchLatestRelease(includePrerelease: Bool) async throws -> AppRelease {
        if includePrerelease {
            let releases = try await getRecentReleases()
            let (newest, manifestURL) = try Self.newestPublishedRelease(in: releases)
            let manifest = try await getManifest(from: manifestURL)
            return try Self.releaseOf(
                manifest: manifest,
                endpoints: endpoints,
                releaseAssets: newest.assets,
                tagName: newest.tagName,
                isPrerelease: newest.prerelease,
                notes: releaseNotesTextOf(newest.body),
                notesKnown: true
            )
        } else {
            let manifest = try await getLatestManifest()
            return try Self.releaseOf(
                manifest: manifest,
                endpoints: endpoints,
                isPrerelease: false,
                notes: nil,
                notesKnown: false
            )
        }
    }

    /// 为待提示的正式版按需补拉发布说明；若已携带说明则零网络请求原样返回，若拉取失败则静默降级为无说明而不中断更新流程。
    public func resolveReleaseNotes(for release: AppRelease) async throws(CancellationError) -> AppRelease {
        if Task.isCancelled {
            throw CancellationError()
        }
        if release.notesKnown {
            return release
        }
        do {
            let rawMarkdown = try await getReleaseNotes(versionName: release.versionName)
            return release.withResolvedNotes(releaseNotesTextOf(rawMarkdown))
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            return release.withResolvedNotes(nil)
        }
    }

    public func getLatestManifest() async throws -> ReleaseManifestDTO {
        try await getManifest(from: endpoints.latestManifestURL)
    }

    public func getManifest(from url: URL) async throws -> ReleaseManifestDTO {
        let data = try await performCredentialFreeGET(url: url, acceptJSON: false)
        return try JSONDecoder().decode(ReleaseManifestDTO.self, from: data)
    }

    public func getRecentReleases() async throws -> [GitHubReleaseDTO] {
        let data = try await performCredentialFreeGET(url: endpoints.recentReleasesURL, acceptJSON: true)
        return try JSONDecoder().decode([GitHubReleaseDTO].self, from: data)
    }

    public func getReleaseNotes(versionName: String) async throws -> String? {
        let url = endpoints.releaseByTagURL(versionName: versionName)
        let data = try await performCredentialFreeGET(url: url, acceptJSON: true)
        let decoded = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
        return decoded.body
    }

    /// 流式下载指定版本的 `.ipa` 安装包，按分块回调原始字节以供写盘与摘要校验。
    @discardableResult
    public func downloadPackage(
        for release: AppRelease,
        options: HTTPFileDownloadOptions = HTTPFileDownloadOptions(),
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void = { _, _ in },
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse {
        var request = URLRequest(url: release.ipaURL)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return try await downloadTransport.download(
            request,
            options: options,
            onResponse: onResponse,
            onChunk: onChunk
        )
    }

    // MARK: - 契约校验纯函数

    /// 校验 `release.json` 客户端契约并构造 `AppRelease`：
    /// - `versionName` 非空、首字符为数字且不含路径跳转；
    /// - `versionCode` 为正整数；
    /// - `sha256` 映射表中**有且仅有一个**以 `.ipa` 结尾的安全文件名键，且摘要为 64 位十六进制（统一归一化为小写）；
    /// - 下载地址优先采用同版本 Release 资产列表中的 `browser_download_url`，缺省回退标准 `releases/download/<tag>/<ipaFileName>`。
    public static func releaseOf(
        manifest: ReleaseManifestDTO,
        endpoints: ReleaseEndpoints,
        releaseAssets: [GitHubReleaseAssetDTO] = [],
        tagName: String? = nil,
        isPrerelease: Bool = false,
        notes: String? = nil,
        notesKnown: Bool = false
    ) throws -> AppRelease {
        guard isValidVersionName(manifest.versionName),
              manifest.versionCode > 0 else {
            throw Failure.badResponse
        }

        let ipaEntries = manifest.sha256.filter { $0.key.hasSuffix(".ipa") }
        guard ipaEntries.count == 1,
              let (ipaFileName, rawDigest) = ipaEntries.first,
              isSafeIpaFileName(ipaFileName),
              isValidSha256Hex(rawDigest) else {
            throw Failure.badResponse
        }

        let resolvedTag = normalizedNonEmptyTag(tagName)
        let ipaURL = resolveAssetDownloadURL(
            ipaFileName: ipaFileName,
            versionName: manifest.versionName,
            tagName: resolvedTag,
            releaseAssets: releaseAssets,
            endpoints: endpoints
        )

        return AppRelease(
            versionName: manifest.versionName,
            versionCode: manifest.versionCode,
            ipaFileName: ipaFileName,
            ipaURL: ipaURL,
            sha256: rawDigest.lowercased(),
            isPrerelease: isPrerelease,
            notes: notes,
            notesKnown: notesKnown
        )
    }

    /// 从最近发布的 Release 列表（按时间从新到旧）中选取首个非草稿且包含唯一有效 `release.json` 资产的版本。
    public static func newestPublishedRelease(
        in releases: [GitHubReleaseDTO]
    ) throws -> (release: GitHubReleaseDTO, manifestURL: URL) {
        for release in releases where !release.draft {
            let manifestAssets = release.assets.filter { $0.name == ReleaseEndpoints.manifestFileName }
            guard manifestAssets.count == 1,
                  let asset = manifestAssets.first,
                  let url = validHTTPURL(from: asset.browserDownloadURL) else {
                continue
            }
            return (release, url)
        }
        throw Failure.badResponse
    }

    // MARK: - Private

    private func performCredentialFreeGET(url: URL, acceptJSON: Bool) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if acceptJSON {
            request.setValue(Self.githubAcceptHeader, forHTTPHeaderField: "Accept")
        }

        var retryCount = 0
        while true {
            try Task.checkCancellation()
            do {
                let (data, response) = try await transport.perform(request, followRedirects: true)
                guard (200...299).contains(response.statusCode) else {
                    throw HTTPStatusError(statusCode: response.statusCode, body: data)
                }
                return data
            } catch {
                if error is CancellationError {
                    throw error
                }
                if let urlError = error as? URLError, urlError.code == .cancelled, Task.isCancelled {
                    throw CancellationError()
                }
                guard retryCount < NetworkConstants.readRetryMax,
                      FailureMapper.isRetryableNetworkError(error) else {
                    throw error
                }
                let delay = (NetworkConstants.readRetryBaseDelayMillis * (UInt64(1) << retryCount)) + jitterMillis()
                retryCount += 1
                try await sleepMillis(delay)
            }
        }
    }

    private static func resolveAssetDownloadURL(
        ipaFileName: String,
        versionName: String,
        tagName: String?,
        releaseAssets: [GitHubReleaseAssetDTO],
        endpoints: ReleaseEndpoints
    ) -> URL {
        let matchingAssets = releaseAssets.filter { $0.name == ipaFileName }
        if matchingAssets.count == 1,
           let browserURL = validHTTPURL(from: matchingAssets[0].browserDownloadURL) {
            return browserURL
        }
        if let tagName {
            return endpoints.assetDownloadURL(
                tagOrVersion: tagName,
                fileName: ipaFileName,
                explicitTag: true
            )
        }
        return endpoints.assetDownloadURL(
            tagOrVersion: versionName,
            fileName: ipaFileName,
            explicitTag: false
        )
    }

    private static func normalizedNonEmptyTag(_ rawTag: String?) -> String? {
        guard let rawTag else { return nil }
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("..") else {
            return nil
        }
        return trimmed
    }

    private static func validHTTPURL(from rawString: String) -> URL? {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private static func isValidVersionName(_ value: String) -> Bool {
        guard !value.isEmpty,
              value.trimmingCharacters(in: .whitespacesAndNewlines) == value,
              !value.contains("..") else {
            return false
        }
        return value.wholeMatch(of: /^[0-9][0-9A-Za-z._-]*$/) != nil
    }

    private static func isSafeIpaFileName(_ name: String) -> Bool {
        guard name.count > 4,
              name.hasSuffix(".ipa"),
              name.trimmingCharacters(in: .whitespacesAndNewlines) == name,
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains(".."),
              (name as NSString).lastPathComponent == name else {
            return false
        }
        return true
    }

    private static func isValidSha256Hex(_ digest: String) -> Bool {
        digest.wholeMatch(of: /^[0-9a-fA-F]{64}$/) != nil
    }
}

/// 当测试只注入基础 `HTTPTransport` 桩而未单独提供 `HTTPFileDownloadTransport` 时，
/// 自动复用逐跳 `perform(_:followRedirects: false)` 完成重定向控制与 `64 KB` 分块切片回调。
private struct TransportBackedDownloadAdapter: HTTPFileDownloadTransport {
    let transport: any HTTPTransport

    func download(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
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
            let (data, response) = try await transport.perform(currentRequest, followRedirects: false)

            if HTTPStreamSingleHopRunner.isRedirectStatusCode(response.statusCode) {
                guard let currentURL = currentRequest.url,
                      let location = response.value(forHTTPHeaderField: "Location")?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      !location.isEmpty,
                      let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL,
                      let scheme = nextURL.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else {
                    throw HTTPStatusError(statusCode: response.statusCode, body: data)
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
                    statusCode: response.statusCode,
                    stallTimeoutSeconds: options.stallTimeoutSeconds
                )
                continue
            }

            guard (200...299).contains(response.statusCode) else {
                throw HTTPStatusError(statusCode: response.statusCode, body: data)
            }

            let totalBytes = HTTPStreamSingleHopRunner.expectedPositiveTotalBytes(from: response)
                ?? (data.isEmpty ? nil : Int64(data.count))
            onResponse(response, totalBytes)
            try HTTPStreamSingleHopRunner.deliverBufferedChunks(
                from: data,
                chunkSizeBytes: options.chunkSizeBytes,
                onChunk: onChunk
            )
            return response
        }
    }
}
