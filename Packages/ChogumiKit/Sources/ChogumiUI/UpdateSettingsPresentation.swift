import ChogumiModel
import Foundation
import SwiftUI

/// 设置 › 版本更新与全局更新面板的布局度量常量。
public enum UpdateSheetLayoutMetrics {
    public static let appGlyphSize: CGFloat = 52
    public static let appGlyphCornerRadius: CGFloat = 12
    public static let notesMaxHeight: CGFloat = 200
    public static let statusIconBoxSize: CGFloat = 40
    public static let statusIconCornerRadius: CGFloat = 12
    public static let fileIconBoxSize: CGFloat = 40
    public static let fileIconCornerRadius: CGFloat = 10
    public static let closeButtonSide: CGFloat = 44
    public static let intervalSegmentedMaxWidth: CGFloat = 204
    public static let sheetTopPaddingWithGrabber: CGFloat = 28
    public static let sheetDetentFraction: CGFloat = 0.62
}

/// 自动检查更新间隔的界面展示文案映射。
public extension UpdateCheckInterval {
    var displayLabel: String {
        switch self {
        case .everyLaunch: "每次打开"
        case .daily: "每天"
        case .weekly: "每周"
        }
    }
}

/// 设置一级主屏「版本更新」入口行的单色线框图标与角标派生纯函数。
public enum SettingsUpdateEntryPresentation {
    public struct RowState: Sendable, Equatable {
        public let iconSystemName: String
        public let badgeText: String?
        public let versionText: String

        public init(
            iconSystemName: String,
            badgeText: String?,
            versionText: String
        ) {
            self.iconSystemName = iconSystemName
            self.badgeText = badgeText
            self.versionText = versionText
        }
    }

    public static func resolveRowState(
        installedVersion: String,
        unignoredRelease: AppRelease?
    ) -> RowState {
        if let unignoredRelease {
            return RowState(
                iconSystemName: "arrow.down.circle",
                badgeText: "\(unignoredRelease.versionName) 可用",
                versionText: installedVersion
            )
        }
        return RowState(
            iconSystemName: "arrow.down.circle",
            badgeText: nil,
            versionText: installedVersion
        )
    }
}

/// 下载字节进度、百分比与校验文件描述纯格式化器（严格禁用中点分隔符）。
public enum UpdateProgressFormatting {
    public static func installedVersionSummary(versionName: String, buildNumber: String) -> String {
        let trimmedBuild = buildNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBuild.isEmpty else { return versionName }
        return "\(versionName) (\(trimmedBuild))"
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let mb = Double(clamped) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        if mb >= 0.1 || clamped == 0 {
            return String(format: "%.1f MB", mb)
        }
        let kb = max(1, Int((Double(clamped) / 1024.0).rounded()))
        return "\(kb) KB"
    }

    public static func progressFraction(receivedBytes: Int64, totalBytes: Int64?) -> Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        let raw = Double(max(0, receivedBytes)) / Double(totalBytes)
        return min(1.0, max(0.0, raw))
    }

    public static func percentageText(receivedBytes: Int64, totalBytes: Int64?) -> String? {
        guard let fraction = progressFraction(receivedBytes: receivedBytes, totalBytes: totalBytes) else {
            return nil
        }
        let roundedPercent = Int((fraction * 100.0).rounded())
        return "\(roundedPercent)%"
    }

    public static func progressDetailText(
        receivedBytes: Int64,
        totalBytes: Int64?,
        isVerifying: Bool
    ) -> String {
        if isVerifying {
            return "正在核验 SHA-256 摘要…"
        }
        let writtenText = formatBytes(receivedBytes)
        if let totalBytes, totalBytes > 0 {
            return "\(writtenText) / \(formatBytes(totalBytes))"
        }
        return "已下载 \(writtenText)"
    }

    public static func verifiedFileSubtitle(fileSizeBytes: Int64) -> String {
        "\(formatBytes(fileSizeBytes))  SHA-256 校验通过"
    }
}

/// 全局四阶段更新底部面板展示模型（单一真源派生，下载进行中优先于待提示版本）。
public enum AppUpdateSheetStage: Sendable, Equatable {
    case offer(AppRelease)
    case downloading(release: AppRelease, receivedBytes: Int64, totalBytes: Int64?, isVerifying: Bool)
    case ready(release: AppRelease, fileURL: URL, fileSizeBytes: Int64)
    case failed(release: AppRelease, failure: Failure)

    public static func resolveStage(
        activeOffer: AppRelease?,
        downloadState: UpdateDownloadState
    ) -> AppUpdateSheetStage? {
        switch downloadState {
        case .idle:
            return activeOffer.map(AppUpdateSheetStage.offer)
        case .downloading(let release, let receivedBytes, let totalBytes, let isVerifying):
            return .downloading(
                release: release,
                receivedBytes: receivedBytes,
                totalBytes: totalBytes,
                isVerifying: isVerifying
            )
        case .ready(let release, let fileURL, let fileSizeBytes):
            return .ready(release: release, fileURL: fileURL, fileSizeBytes: fileSizeBytes)
        case .failed(let release, let failure):
            return .failed(release: release, failure: failure)
        }
    }

    public var release: AppRelease {
        switch self {
        case .offer(let release),
             .downloading(let release, _, _, _),
             .ready(let release, _, _),
             .failed(let release, _):
            release
        }
    }

    /// 仅在下载或流式校验进行中锁定面板手势关闭，避免用户误滑以为后台中断。
    public var isInteractiveDismissDisabled: Bool {
        if case .downloading = self {
            return true
        }
        return false
    }

    /// 同容器阶段淡变标识：仅随阶段种类与版本变化，分块字节推进时不触发重挂载闪烁。
    public var stageIdentity: String {
        switch self {
        case .offer(let release):
            "offer:\(release.versionCode)"
        case .downloading(let release, _, _, _):
            "downloading:\(release.versionCode)"
        case .ready(let release, _, _):
            "ready:\(release.versionCode)"
        case .failed(let release, _):
            "failed:\(release.versionCode)"
        }
    }

    public static func offerTitle(for release: AppRelease) -> String {
        release.isPrerelease
            ? "发现预发布版 \(release.versionName)"
            : "发现新版本 \(release.versionName)"
    }

    public static func offerBody(for release: AppRelease) -> String {
        if release.isPrerelease {
            return "预发布版供抢先体验尚未转正的新功能，可能仍存在未完善之处。下载并完成 SHA-256 校验后，可通过系统分享菜单导入安装工具或存储到「文件」，覆盖安装后本地数据均保留。"
        }
        return "下载并完成 SHA-256 校验后，可通过系统分享菜单导入安装工具或存储到「文件」，覆盖安装后本地数据与登录状态均保留。"
    }
}

/// 版本更新设置控件的实时同步乐观绑定构造器：
/// `get` 与去重守卫每次动态调用 `readLive()` 读取实时状态（严禁捕获构造时刻的按值快照常量），
/// 确保 `Picker(.segmented)` 与 `Toggle` 在同帧执行 `set` 后立即重读同一 `Binding` 实例时即刻观测到新值。
@MainActor
public enum UpdateSettingsControlBindings {
    public static func distinctBinding<Value: Equatable>(
        readLive: @escaping @MainActor () -> Value,
        writeOptimistic: @escaping @MainActor (Value) -> Void
    ) -> Binding<Value> {
        Binding(
            get: { readLive() },
            set: { nextValue in
                let current = readLive()
                guard nextValue != current else { return }
                writeOptimistic(nextValue)
            }
        )
    }
}
