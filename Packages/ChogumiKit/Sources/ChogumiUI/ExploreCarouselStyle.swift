import ChogumiModel
import Foundation

/// 顶部轮播固定在普通模块之前，呈现偏好按作品分类保存，独立于模块布局。
public nonisolated enum ExploreCarouselStyle: String, CaseIterable, Sendable {
    case cinema
    case folio
    case curtain

    public var title: String {
        switch self {
        case .cinema: "影院"
        case .folio: "扉页"
        case .curtain: "流幕"
        }
    }

    public static func stored(_ raw: String) -> Self {
        Self(rawValue: raw) ?? .cinema
    }

    public static func storageKey(for type: SubjectType) -> String {
        "explore.carousel.style.\(type.rawValue)"
    }

    public static func index(at fraction: CGFloat, count: Int) -> Int {
        guard count > 1, fraction.isFinite else { return 0 }
        return Int((min(1, max(0, fraction)) * CGFloat(count - 1)).rounded())
    }

    /// 相对于拿起手机时的姿态，转动约 15° 到达最大视差。
    public static func tilt(radians: Double) -> Double {
        guard radians.isFinite else { return 0 }
        return min(4, max(-4, radians * 15))
    }
}
