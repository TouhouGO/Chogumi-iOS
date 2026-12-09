import ChogumiModel
import Foundation
import SwiftUI

/// 图片数据提供器缺省错误（未注入真实缓存仓库时抛出）。
public enum ImageDataProviderError: Error, Sendable, Equatable {
    case unavailable
}

/// 跨模块图片数据提供协议：由 App 壳对接图片缓存仓库，保持 `ChogumiUI` 零网络与存储依赖。
public protocol ImageDataProviding: Sendable {
    /// 同步读取指定地址的内存缓存字节；未命中返回 `nil`。
    func cachedMemoryData(for url: URL) -> Data?
    /// 按候选顺序同步查找首个命中内存缓存的字节（如低分辨率封面占位）；未命中返回 `nil`。
    func firstCachedMemoryData(in candidates: [URL]) -> Data?
    /// 按候选顺序异步查找首个已缓存在内存或磁盘中的图片字节（不触发网络请求），用于内存淘汰后的低清占位回退。
    func firstCachedData(in candidates: [URL]) async -> Data?
    /// 异步加载图片原始字节（响应结构化并发取消）。
    func loadImageData(from url: URL) async throws -> Data
}

public extension ImageDataProviding {
    func firstCachedMemoryData(in candidates: [URL]) -> Data? {
        for url in candidates {
            if let data = cachedMemoryData(for: url) {
                return data
            }
        }
        return nil
    }

    func firstCachedData(in candidates: [URL]) async -> Data? {
        firstCachedMemoryData(in: candidates)
    }
}

/// 预览与测试用的空图片提供器：永不发起网络请求。
public struct EmptyImageDataProvider: ImageDataProviding, Equatable {
    public init() {}

    public func cachedMemoryData(for url: URL) -> Data? {
        nil
    }

    public func firstCachedMemoryData(in candidates: [URL]) -> Data? {
        nil
    }

    public func loadImageData(from url: URL) async throws -> Data {
        throw ImageDataProviderError.unavailable
    }
}

/// 跨模块媒体地址解析协议：屏蔽站点域名、画质档位与图床规则，避免 `ChogumiUI` 持有任何站点路径细节。
public protocol MediaURLResolving: Sendable {
    /// 按画质档位解析作品封面加载地址。
    func coverURL(raw: String?, quality: CoverQuality) -> URL?
    /// 按目标像素宽与画质档位解析作品封面加载地址。
    func coverURL(raw: String?, quality: CoverQuality, widthPx: Int) -> URL?
    /// 按画质档位解析角色、人物与用户肖像加载地址（`.large` / `.original` 升级至高清 `/l/`，`.auto` 保留列表低清缩略图）。
    func portraitURL(raw: String?, quality: CoverQuality) -> URL?
    /// 生成封面与肖像候选预览地址列表，供高清图加载前优先命中已缓存缩略图占位。
    func thumbnailURLs(for raw: String?) -> [URL]
    /// 将归一化表情编码解析为表情图片地址。
    func smileyURL(code: String) -> URL?
    /// 将富文本图片或相册原始路径解析为可加载地址。
    func resolveBBCodeImageURL(raw: String?) -> URL?
    /// 将支持的站点缩略图地址升级为原图地址（外链图原样返回），供全屏图片查看器加载、保存与分享。
    func originalImageURL(for url: URL) -> URL
    /// 将封面原始地址或其缩放变体归一为统一调色板缓存键。
    func canonicalCoverKey(for raw: String?) -> String?
    /// 判断头像地址是否为站点默认占位图。
    func isDefaultAvatarURL(_ raw: String?) -> Bool
    /// 拼装站点社区组件介绍页地址（由网络层 `BgmWeb.devAppURL(id:)` 提供，避免 `ChogumiUI` 硬编码站点路径）。
    func devAppURL(id: Int) -> String
}

public extension MediaURLResolving {
    func coverURL(raw: String?, quality: CoverQuality, widthPx: Int) -> URL? {
        coverURL(raw: raw, quality: quality)
    }

    func portraitURL(raw: String?, quality: CoverQuality) -> URL? {
        coverURL(raw: raw, quality: quality)
    }

    func originalImageURL(for url: URL) -> URL {
        url
    }

    func canonicalCoverKey(for raw: String?) -> String? {
        nil
    }

    func isDefaultAvatarURL(_ raw: String?) -> Bool {
        false
    }

    func devAppURL(id: Int) -> String {
        ""
    }
}

/// 预览与测试用的空媒体地址解析器。
public struct EmptyMediaURLResolver: MediaURLResolving, Equatable {
    public init() {}

    public func coverURL(raw: String?, quality: CoverQuality) -> URL? {
        nil
    }

    public func thumbnailURLs(for raw: String?) -> [URL] {
        []
    }

    public func smileyURL(code: String) -> URL? {
        nil
    }

    public func resolveBBCodeImageURL(raw: String?) -> URL? {
        nil
    }
}

/// 站内强类型路由回调包装：通过 SwiftUI 环境向下注入，解耦共享组件与导航栈实现。
public struct InAppRouteHandler: Sendable {
    private let handler: @MainActor @Sendable (InAppRoute) -> Void

    public static let noop = InAppRouteHandler { _ in }

    public init(_ handler: @escaping @MainActor @Sendable (InAppRoute) -> Void) {
        self.handler = handler
    }

    @MainActor
    public func callAsFunction(_ route: InAppRoute) {
        handler(route)
    }
}

public extension EnvironmentValues {
    @Entry var chogumiImageProvider: any ImageDataProviding = EmptyImageDataProvider()
    @Entry var chogumiMediaURLResolver: any MediaURLResolving = EmptyMediaURLResolver()
    @Entry var chogumiRouteHandler: InAppRouteHandler = .noop
}
