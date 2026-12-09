import ChogumiModel
import Foundation
import Observation

/// 单套应用图标的界面展示与系统备用图标名映射规格。
public struct AppIconSpec: Identifiable, Sendable, Equatable, Hashable {
    public let icon: AppIcon
    /// 传给 `UIApplication.setAlternateIconName(_:)` 的备用图标名；主图标恒为 `nil`。
    public let alternateIconName: String?
    /// 随包 `Assets.xcassets` 中预渲染的明暗自适应图标预览资源名。
    public let previewAssetName: String
    /// 完整无障碍读屏名称（与安卓端图标命名口径一致）。
    public let displayName: String
    /// 5 列紧凑网格下的两字标签，确保动态字号下稳定单行不截断。
    public let shortLabel: String

    public var id: AppIcon { icon }

    public init(
        icon: AppIcon,
        alternateIconName: String?,
        previewAssetName: String,
        displayName: String,
        shortLabel: String
    ) {
        self.icon = icon
        self.alternateIconName = alternateIconName
        self.previewAssetName = previewAssetName
        self.displayName = displayName
        self.shortLabel = shortLabel
    }
}

/// 5 套 Chogumi 桌面图标的唯一目录与系统名称双向映射（严禁在业务视图中散落字符串硬编码）。
public enum AppIconCatalog {
    public static let allSpecs: [AppIconSpec] = AppIcon.allCases.map(spec(for:))

    /// 供构建配置与门禁核对的全部 4 个备用图标名（按枚举顺序排列，不含主图标 `AppIcon`）。
    public static let alternateIconNames: [String] = AppIcon.allCases.compactMap {
        spec(for: $0).alternateIconName
    }

    public static func spec(for icon: AppIcon) -> AppIconSpec {
        switch icon {
        case .sakuraPink:
            AppIconSpec(
                icon: .sakuraPink,
                alternateIconName: nil,
                previewAssetName: "AppIconPreviewSakuraPink",
                displayName: "粉色樱花",
                shortLabel: "粉樱"
            )
        case .sakuraRainbow:
            AppIconSpec(
                icon: .sakuraRainbow,
                alternateIconName: "AppIconSakuraRainbow",
                previewAssetName: "AppIconPreviewSakuraRainbow",
                displayName: "彩色樱花",
                shortLabel: "彩樱"
            )
        case .tvNavy:
            AppIconSpec(
                icon: .tvNavy,
                alternateIconName: "AppIconTvNavy",
                previewAssetName: "AppIconPreviewTvNavy",
                displayName: "藏青小电视",
                shortLabel: "藏青"
            )
        case .tvPink:
            AppIconSpec(
                icon: .tvPink,
                alternateIconName: "AppIconTvPink",
                previewAssetName: "AppIconPreviewTvPink",
                displayName: "粉色小电视",
                shortLabel: "粉白"
            )
        case .tvOnPink:
            AppIconSpec(
                icon: .tvOnPink,
                alternateIconName: "AppIconTvOnPink",
                previewAssetName: "AppIconPreviewTvOnPink",
                displayName: "粉底小电视",
                shortLabel: "粉底"
            )
        }
    }

    /// 从 `UIApplication.alternateIconName` 反解当前生效图标；`nil` 或未知名称回落主图标 `.sakuraPink`。
    public static func icon(forAlternateIconName name: String?) -> AppIcon {
        guard let name, !name.isEmpty else {
            return .default
        }
        return AppIcon.allCases.first { spec(for: $0).alternateIconName == name } ?? .default
    }
}

/// 隔离 `UIApplication` 图标切换接口的最小平台适配器协议（主线程执行，供单元测试确定性验证并发与失败回滚）。
@MainActor
public protocol AppIconPlatformClient: AnyObject {
    var supportsAlternateIcons: Bool { get }
    var currentAlternateIconName: String? { get }
    func setAlternateIconName(_ alternateIconName: String?) async throws
}

/// 一次应用图标切换请求的收敛结果。
public enum AppIconSwitchOutcome: Sendable, Equatable {
    case applied(AppIcon)
    case unchanged(AppIcon)
    case unsupported(current: AppIcon)
    case failed(attempted: AppIcon, current: AppIcon, message: String)
}

/// 串行防连点应用图标切换协调器：
/// - 以系统 `alternateIconName` 为唯一真源，不额外落盘影子偏好；
/// - 连续快速点选多个图标时合并中间项、严格串行调用 `setAlternateIconName`，最终收敛到最后一次点击；
/// - 切换失败且无更新点击时立即回滚 `currentIcon` 至系统当前真实图标并返回可读提示。
@Observable
@MainActor
public final class AppIconSwitchCoordinator {
    public private(set) var currentIcon: AppIcon
    public private(set) var isSwitching = false
    public private(set) var supportsAlternateIcons: Bool

    @ObservationIgnored private let client: any AppIconPlatformClient
    @ObservationIgnored private var pendingTarget: AppIcon?

    public init(client: any AppIconPlatformClient) {
        self.client = client
        self.supportsAlternateIcons = client.supportsAlternateIcons
        self.currentIcon = AppIconCatalog.icon(forAlternateIconName: client.currentAlternateIconName)
    }

    /// 回到前台时向系统重读当前实际图标；若本轮正在执行切换则暂不覆盖乐观态，待切换循环落定后再核对。
    public func syncFromSystem() {
        supportsAlternateIcons = client.supportsAlternateIcons
        guard !isSwitching else { return }
        let systemIcon = AppIconCatalog.icon(forAlternateIconName: client.currentAlternateIconName)
        if currentIcon != systemIcon {
            currentIcon = systemIcon
        }
    }

    /// 选中目标桌面图标；与系统当前一致且无在途切换时直接无操作，避免弹出冗余系统提示框。
    @discardableResult
    public func select(_ target: AppIcon) async -> AppIconSwitchOutcome {
        supportsAlternateIcons = client.supportsAlternateIcons
        guard supportsAlternateIcons else {
            let actual = AppIconCatalog.icon(forAlternateIconName: client.currentAlternateIconName)
            currentIcon = actual
            return .unsupported(current: actual)
        }

        if isSwitching {
            pendingTarget = target
            currentIcon = target
            return .unchanged(target)
        }

        let initialActual = AppIconCatalog.icon(forAlternateIconName: client.currentAlternateIconName)
        if target == initialActual {
            currentIcon = initialActual
            return .unchanged(initialActual)
        }

        isSwitching = true
        pendingTarget = target
        currentIcon = target
        var lastError: (any Error)?
        var lastAttempted = target
        var appliedAny = false

        while let next = pendingTarget {
            pendingTarget = nil
            let actualBefore = AppIconCatalog.icon(forAlternateIconName: client.currentAlternateIconName)
            if next == actualBefore {
                lastError = nil
                continue
            }
            lastAttempted = next
            let alternateName = AppIconCatalog.spec(for: next).alternateIconName
            do {
                try await client.setAlternateIconName(alternateName)
                appliedAny = true
                lastError = nil
            } catch {
                lastError = error
            }
        }

        isSwitching = false
        let finalActual = AppIconCatalog.icon(forAlternateIconName: client.currentAlternateIconName)
        currentIcon = finalActual

        if lastError != nil {
            return .failed(attempted: lastAttempted, current: finalActual, message: "未能更换应用图标，请稍后再试。")
        }
        return appliedAny ? .applied(finalActual) : .unchanged(finalActual)
    }
}
