import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation

/// App 壳层图片数据适配器：将 `ChogumiUI.ImageDataProviding` 桥接到 `ChogumiData.ImageCacheRepository`，
/// 保持 `ChogumiUI` 零网络与存储依赖，并避免跨模块追溯协议遵循告警。
nonisolated struct AppImageDataProvider: ImageDataProviding {
    private let repository: ImageCacheRepository

    init(repository: ImageCacheRepository) {
        self.repository = repository
    }

    func cachedMemoryData(for url: URL) -> Data? {
        repository.cachedMemoryData(for: url)
    }

    func firstCachedMemoryData(in candidates: [URL]) -> Data? {
        repository.firstCachedMemoryData(in: candidates)
    }

    func firstCachedData(in candidates: [URL]) async -> Data? {
        await repository.firstCachedData(in: candidates)
    }

    func loadImageData(from url: URL) async throws -> Data {
        switch try await repository.load(url: url) {
        case .success(let data):
            return data
        case .failed(let failure):
            throw failure
        }
    }
}

/// App 壳层媒体地址适配器：将 `ChogumiUI.MediaURLResolving` 桥接到 `ChogumiNetwork.BgmWeb`，
/// 保持站点域名、封面画质档位、全 7 家族表情与富文本图片路径规则唯一收口于网络层。
nonisolated struct AppMediaURLResolver: MediaURLResolving {
    static let defaultAutoCoverWidthPx = 400

    init() {}

    func coverURL(raw: String?, quality: CoverQuality) -> URL? {
        coverURL(raw: raw, quality: quality, widthPx: Self.defaultAutoCoverWidthPx)
    }

    func coverURL(raw: String?, quality: CoverQuality, widthPx: Int) -> URL? {
        guard let raw, let normalized = BgmWeb.normalizeMediaURL(raw) else {
            return nil
        }
        let targetWidth = widthPx > 0 ? widthPx : Self.defaultAutoCoverWidthPx
        let resolved = BgmWeb.coverURL(for: normalized, widthPx: targetWidth, quality: quality)
        return Self.httpURL(from: resolved)
    }

    func portraitURL(raw: String?, quality: CoverQuality) -> URL? {
        guard let raw, let normalized = BgmWeb.normalizeMediaURL(raw) else {
            return nil
        }
        let resolved = BgmWeb.portraitURL(for: normalized, quality: quality)
        return Self.httpURL(from: resolved)
    }

    func thumbnailURLs(for raw: String?) -> [URL] {
        guard let raw, let normalized = BgmWeb.normalizeMediaURL(raw) else {
            return []
        }
        return BgmWeb.thumbnailURLs(for: normalized).compactMap(Self.httpURL(from:))
    }

    func smileyURL(code: String) -> URL? {
        BgmWeb.smileyURL(code: code)
    }

    func resolveBBCodeImageURL(raw: String?) -> URL? {
        guard let raw, let resolved = BgmWeb.resolveBBCodeImageURL(raw) else {
            return nil
        }
        return Self.httpURL(from: resolved)
    }

    func originalImageURL(for url: URL) -> URL {
        let upgraded = BgmWeb.originalImageURL(for: url.absoluteString)
        return Self.httpURL(from: upgraded) ?? url
    }

    func canonicalCoverKey(for raw: String?) -> String? {
        guard let raw else { return nil }
        return BgmWeb.canonicalCoverKey(for: raw)
    }

    func isDefaultAvatarURL(_ raw: String?) -> Bool {
        BgmWeb.isDefaultAvatarURL(raw)
    }

    func devAppURL(id: Int) -> String {
        BgmWeb.devAppURL(id: id)
    }

    private static func httpURL(from string: String) -> URL? {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }
}
