import ChogumiData
import ChogumiModel
import Foundation
import Observation

/// 设置主屏状态机：负责图片缓存体积统计与三级图片缓存清理（不涉及账号级服务端状态）。
@Observable
@MainActor
final class SettingsViewModel {
    let container: AppContainer

    private(set) var imageCacheBytes: Int?
    private(set) var isClearingImageCache = false

    @ObservationIgnored private var cacheLoadGeneration: UInt64 = 0
    @ObservationIgnored private var cacheLoadTask: Task<Void, Never>?
    @ObservationIgnored private var cacheClearTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
    }

    isolated deinit {
        cacheLoadTask?.cancel()
        cacheClearTask?.cancel()
    }

    func refreshImageCacheSize() {
        guard !isClearingImageCache else { return }
        cacheLoadGeneration &+= 1
        let generation = cacheLoadGeneration
        cacheLoadTask?.cancel()
        cacheLoadTask = Task { [weak self] in
            guard let self else { return }
            let bytes = await self.container.totalImageCacheBytes()
            guard !Task.isCancelled,
                  generation == self.cacheLoadGeneration,
                  !self.isClearingImageCache else { return }
            self.imageCacheBytes = bytes
        }
    }

    func clearImageCache() {
        guard !isClearingImageCache else { return }
        cacheLoadGeneration &+= 1
        cacheLoadTask?.cancel()
        cacheLoadTask = nil
        isClearingImageCache = true
        cacheClearTask?.cancel()
        cacheClearTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isClearingImageCache = false
            }
            await self.container.clearAllImageCaches()
            guard !Task.isCancelled else { return }
            let remaining = await self.container.totalImageCacheBytes()
            guard !Task.isCancelled else { return }
            self.imageCacheBytes = remaining
        }
    }
}
