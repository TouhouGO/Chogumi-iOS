import ChogumiModel
import Foundation

/// GitHub Release 更新检查与附件下载地址构造器：
/// - 发布仓库由 `Info.plist` 或调用方明确提供。
/// - 构造的全部请求均禁用自动 Cookie 处理且不携带任何站点认证头。
public struct ReleaseEndpoints: Sendable, Equatable, Hashable {
    public static let releaseRepositoryInfoPlistKey = "ChogumiReleaseRepository"
    public static let infoPlistRepositoryKey = "ChogumiUpdateRepository"
    public static let sourceRepositoryInfoPlistKey = "ChogumiSourceRepository"
    public static let manifestFileName = "release.json"
    public static let defaultRecentReleasesLimit = 10

    public let owner: String
    public let repo: String
    public let webBaseURL: URL
    public let apiBaseURL: URL
    public let recentReleasesLimit: Int

    public var repository: String {
        "\(owner)/\(repo)"
    }

    public init?(
        repository: String,
        webBaseURL: URL = URL(string: "https://github.com")!,
        apiBaseURL: URL = URL(string: "https://api.github.com")!,
        recentReleasesLimit: Int = Self.defaultRecentReleasesLimit
    ) {
        guard let resolved = Self.parseRepository(repository) else { return nil }
        self.owner = resolved.owner
        self.repo = resolved.repo
        self.webBaseURL = webBaseURL
        self.apiBaseURL = apiBaseURL
        self.recentReleasesLimit = max(1, min(100, recentReleasesLimit))
    }

    /// 严格校验并构造 `ReleaseEndpoints`；当 `repository` 不是合法的 `owner/repo` 时返回 `nil`。
    public static func validated(
        repository: String,
        webBaseURL: URL = URL(string: "https://github.com")!,
        apiBaseURL: URL = URL(string: "https://api.github.com")!,
        recentReleasesLimit: Int = Self.defaultRecentReleasesLimit
    ) -> ReleaseEndpoints? {
        Self(repository: repository, webBaseURL: webBaseURL, apiBaseURL: apiBaseURL,
             recentReleasesLimit: recentReleasesLimit)
    }

    public static func resolveRepository(from infoDictionary: [String: Any]?) -> String? {
        fromBundleInfoDictionary(infoDictionary)?.repository
    }

    public static func fromBundleInfoDictionary(_ infoDictionary: [String: Any]?) -> ReleaseEndpoints? {
        for key in [releaseRepositoryInfoPlistKey, infoPlistRepositoryKey] {
            if let raw = infoDictionary?[key] as? String, let endpoints = Self(repository: raw) {
                return endpoints
            }
        }
        return nil
    }

    public var repositoryURL: URL {
        webBaseURL.appending(path: owner, directoryHint: .isDirectory)
            .appending(path: repo, directoryHint: .notDirectory)
    }

    /// 最新正式版（不含草稿与预发布）的 `release.json` 地址：
    /// `https://github.com/<owner>/<repo>/releases/latest/download/release.json`
    public var latestManifestURL: URL {
        webBaseURL
            .appending(path: owner, directoryHint: .isDirectory)
            .appending(path: repo, directoryHint: .isDirectory)
            .appending(path: "releases", directoryHint: .isDirectory)
            .appending(path: "latest", directoryHint: .isDirectory)
            .appending(path: "download", directoryHint: .isDirectory)
            .appending(path: Self.manifestFileName, directoryHint: .notDirectory)
    }

    /// 最近发布的若干个 Release 列表（含正式版与预发布版，未认证请求不含草稿）：
    /// `https://api.github.com/repos/<owner>/<repo>/releases?per_page=10`
    public var recentReleasesURL: URL {
        let base = apiBaseURL
            .appending(path: "repos", directoryHint: .isDirectory)
            .appending(path: owner, directoryHint: .isDirectory)
            .appending(path: repo, directoryHint: .isDirectory)
            .appending(path: "releases", directoryHint: .notDirectory)
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return base
        }
        components.queryItems = [URLQueryItem(name: "per_page", value: String(recentReleasesLimit))]
        return components.url ?? base
    }

    /// 指定版本标签（`v<versionName>`）的单个 Release 详情接口地址，用于按需读取发布说明：
    /// `https://api.github.com/repos/<owner>/<repo>/releases/tags/v<versionName>`
    public func releaseByTagURL(versionName: String) -> URL {
        let tag = Self.canonicalTagName(forVersionName: versionName)
        return apiBaseURL
            .appending(path: "repos", directoryHint: .isDirectory)
            .appending(path: owner, directoryHint: .isDirectory)
            .appending(path: repo, directoryHint: .isDirectory)
            .appending(path: "releases", directoryHint: .isDirectory)
            .appending(path: "tags", directoryHint: .isDirectory)
            .appending(path: tag, directoryHint: .notDirectory)
    }

    /// 指定版本或显式 Git 标签下的 Release 附件下载地址：
    /// `https://github.com/<owner>/<repo>/releases/download/<tag>/<fileName>`
    public func assetDownloadURL(
        tagOrVersion: String,
        fileName: String,
        explicitTag: Bool = false
    ) -> URL {
        let tag = explicitTag ? tagOrVersion : Self.canonicalTagName(forVersionName: tagOrVersion)
        return webBaseURL
            .appending(path: owner, directoryHint: .isDirectory)
            .appending(path: repo, directoryHint: .isDirectory)
            .appending(path: "releases", directoryHint: .isDirectory)
            .appending(path: "download", directoryHint: .isDirectory)
            .appending(path: tag, directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)
    }

    public static func canonicalTagName(forVersionName versionName: String) -> String {
        versionName.hasPrefix("v") ? versionName : "v\(versionName)"
    }

    private static func parseRepository(_ raw: String) -> (owner: String, repo: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let owner = String(parts[0])
        let repo = String(parts[1])
        guard isValidSegment(owner), isValidSegment(repo),
              !["touhougo/chogumi-ios-dev", "touhougo/chogumi"].contains(trimmed.lowercased()) else {
            return nil
        }
        return (owner, repo)
    }

    private static func isValidSegment(_ segment: String) -> Bool {
        guard !segment.isEmpty,
              segment != ".",
              segment != "..",
              !segment.contains("..") else {
            return false
        }
        return segment.wholeMatch(of: /^[A-Za-z0-9._-]+$/) != nil
    }
}
