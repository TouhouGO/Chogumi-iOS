import ChogumiModel
import Foundation

/// 缓存新鲜度（TTL）策略与判断的唯一入口。
public enum CacheTTL {
    /// 每日放送：半天级排期微调（12 小时）。
    public static let calendarMillis: Int64 = 12 * 60 * 60 * 1000
    /// 用户资料（10 分钟）。
    public static let userProfileMillis: Int64 = 10 * 60 * 1000
    /// 条目详情及其关联元数据（24 小时）。
    public static let subjectDetailMillis: Int64 = 24 * 60 * 60 * 1000
    /// 章节列表（24 小时）。
    public static let episodesMillis: Int64 = 24 * 60 * 60 * 1000
    /// 首页进度区块（10 分钟）。
    public static let homeProgressMillis: Int64 = 10 * 60 * 1000
    /// 搜索首屏与探索页货架缓存新鲜期（30 分钟）。
    public static let searchFirstPageMillis: Int64 = 30 * 60 * 1000
    /// 个人收藏列表（10 分钟）。
    public static let userCollectionsMillis: Int64 = 10 * 60 * 1000
    /// 频道热门标签目录刷新周期（7 天）。
    public static let tagCatalogRefreshMillis: Int64 = 7 * 24 * 60 * 60 * 1000
    /// 永久有效。
    public static let infiniteMillis: Int64 = .max

    /// 未知时间戳（`nil` 或 `<= 0`）视为已过期，以触发后台刷新并自愈时间戳。
    public static func isCacheStale(
        cachedAtMillis: Int64?,
        ttlMillis: Int64,
        nowMillis: Int64
    ) -> Bool {
        if ttlMillis >= infiniteMillis {
            return false
        }
        guard let cachedAtMillis, cachedAtMillis > 0 else {
            return true
        }
        return nowMillis - cachedAtMillis >= ttlMillis
    }
}
