import ChogumiModel
import Foundation
import SwiftUI

/// 设置套件布局度量：收口裸图标槽位、配色色板与列表卡片常量，避免业务页散落硬编码尺寸。
public enum SettingsLayoutMetrics {
    public static let rootIconSlotWidth: CGFloat = 26
    public static let rootIconSymbolSize: CGFloat = 17
    public static let rootRowIconTitleSpacing: CGFloat = 14
    public static let rowIconSymbolSize: CGFloat = 15
    public static let subpageIconSlotWidth: CGFloat = 22
    public static let profileAvatarSize: CGFloat = 44
    public static let filterListAvatarSize: CGFloat = 36
    public static let swatchColumns: Int = 5
    public static let swatchOrbSize: CGFloat = 40
    public static let swatchRingLineWidth: CGFloat = 2.5
    public static let appIconColumns: Int = 5
    public static let appIconTileSize: CGFloat = 52
    public static let appIconCornerRadiusRatio: CGFloat = 0.225
    public static let appIconRingPadding: CGFloat = 3.5
    public static let appIconRingLineWidth: CGFloat = 2.5
    public static let aboutGlyphSize: CGFloat = 68
    public static let aboutGlyphCornerRadius: CGFloat = 15.3
}

/// 设置一级菜单分类的标题、单色线框 SF Symbol 与分组切片唯一映射。
public extension SettingsSection {
    var title: String {
        switch self {
        case .appearance: "外观与排版"
        case .homeAndProgress: "首页与进度"
        case .ratingsAndCommunity: "评分与社区"
        case .contentFilter: "内容过滤"
        case .notifications: "通知"
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: "circle.lefthalf.filled"
        case .homeAndProgress: "square.stack"
        case .ratingsAndCommunity: "bubble.left"
        case .contentFilter: "hand.raised"
        case .notifications: "bell"
        }
    }

    /// 从可见分类列表中提取「偏好」分组的核心四项分类。
    static func preferenceSections(from visibleSections: [SettingsSection]) -> [SettingsSection] {
        visibleSections.filter { $0 != .notifications }
    }

    /// 从可见分类列表中提取「连接与通知」分组的通知分类项（未登录时为空）。
    static func connectionSections(from visibleSections: [SettingsSection]) -> [SettingsSection] {
        visibleSections.filter { $0 == .notifications }
    }
}

/// 设置一级根页统一前置单色线框符号：固定 `26pt` 居中槽位，无彩色圆角底盒。
public struct ChogumiSettingsLeadingIcon: View {
    public let systemName: String
    public let tint: Color

    public init(
        systemName: String,
        tint: Color = ChogumiColors.inkPrimary
    ) {
        self.systemName = systemName
        self.tint = tint
    }

    public var body: some View {
        Image(systemName: systemName)
            .font(.system(size: SettingsLayoutMetrics.rootIconSymbolSize, weight: .regular))
            .imageScale(.medium)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(tint)
            .frame(
                width: SettingsLayoutMetrics.rootIconSlotWidth,
                height: SettingsLayoutMetrics.rootIconSlotWidth
            )
            .accessibilityHidden(true)
    }
}

public extension View {
    /// 设置根页与全部设置子页统一的分组列表画布与顶栏边缘渐进柔化修饰。
    func chogumiSettingsListChrome() -> some View {
        self
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
    }

    /// 设置根页与全部设置子页统一的抬升卡片背景板、细分割线着色与分组抬头样式。
    func chogumiSettingsCardSection() -> some View {
        self
            .listRowBackground(ChogumiColors.elevated)
            .listRowSeparatorTint(ChogumiColors.strokeSubtle)
            .textCase(nil)
    }

    /// 将含前置图标或头像的设置行内缩分割线锚定至主标题文字左缘，禁止延伸至前置图标下方。
    func chogumiSettingsSeparatorLeading() -> some View {
        self.alignmentGuide(.listRowSeparatorLeading) { dimensions in
            dimensions[.leading]
        }
    }
}

/// 设置页图片缓存体积格式化（统一文件字节换算，零字节稳定输出 `0 MB`）。
public enum SettingsCacheSizeFormatting {
    public static func format(bytes: Int) -> String {
        let clamped = max(0, bytes)
        if clamped == 0 {
            return "0 MB"
        }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: Int64(clamped))
    }
}

/// 关于页随包/运行时第三方声明条目。
public struct SettingsThirdPartyNotice: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let url: URL

    public init(id: String, name: String, subtitle: String, url: URL) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.url = url
    }
}

/// 关于页许可声明文档条目（满足 GPL-3.0 第 5 条版权、无担保与许可阅读要求）。
public struct SettingsLicenseDocument: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let summary: String
    public let fullTextURL: URL?

    public init(id: String, title: String, summary: String, fullTextURL: URL?) {
        self.id = id
        self.title = title
        self.summary = summary
        self.fullTextURL = fullTextURL
    }
}

/// 关于页外部链接与第三方署名清单唯一目录（仅列出 iOS 客户端实际使用的素材与运行时数据）。
public enum SettingsAboutCatalog {
    public static let copyrightLine = "Copyright © TouhouGO"
    public static let warrantyNotice = "Chogumi 按 GNU GPL-3.0 协议分发，按「现状」提供，不附带任何明示或默示担保。"

    public static let ownerHomepageURL = URL(string: "https://github.com/TouhouGO")!

    public static let licenses: [SettingsLicenseDocument] = [
        SettingsLicenseDocument(
            id: "gpl-3.0",
            title: "GNU General Public License v3.0",
            summary: """
            GNU GENERAL PUBLIC LICENSE
            Version 3, 29 June 2007

            Chogumi is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

            Chogumi is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

            You should have received a copy of the GNU General Public License along with this program. If not, see https://www.gnu.org/licenses/gpl-3.0.html.
            """,
            fullTextURL: URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!
        ),
        SettingsLicenseDocument(
            id: "cc-by-4.0",
            title: "Creative Commons Attribution 4.0",
            summary: """
            Creative Commons Attribution 4.0 International (CC BY 4.0)

            Broadcast schedule metadata displayed in Calendar and Today is retrieved at runtime from bangumi-data and attributed under the Creative Commons Attribution 4.0 International License.

            Full license text: https://creativecommons.org/licenses/by/4.0/legalcode
            """,
            fullTextURL: URL(string: "https://creativecommons.org/licenses/by/4.0/legalcode")!
        ),
        SettingsLicenseDocument(
            id: "cc0-1.0",
            title: "Creative Commons Zero v1.0 Universal",
            summary: """
            Creative Commons Zero v1.0 Universal (CC0 1.0)

            Vector platform marks sourced from Simple Icons are dedicated under CC0 1.0; brand trademarks remain the property of their respective owners.

            Full license text: https://creativecommons.org/publicdomain/zero/1.0/legalcode
            """,
            fullTextURL: URL(string: "https://creativecommons.org/publicdomain/zero/1.0/legalcode")!
        ),
    ]

    public static let thirdPartyNotices: [SettingsThirdPartyNotice] = [
        SettingsThirdPartyNotice(
            id: "bangumi-data",
            name: "bangumi-data",
            subtitle: "放送时刻表运行时数据  CC-BY-4.0",
            url: URL(string: "https://github.com/bangumi-data/bangumi-data")!
        ),
        SettingsThirdPartyNotice(
            id: "simple-icons",
            name: "Simple Icons",
            subtitle: "平台矢量标识  CC0 1.0 与各品牌商标声明",
            url: URL(string: "https://simpleicons.org")!
        ),
        SettingsThirdPartyNotice(
            id: "bangumi-smileys",
            name: "Bangumi 表情",
            subtitle: "版权归 bgm.tv 与原作者所有",
            url: URL(string: "https://lain.bgm.tv/img/smiles/")!
        ),
    ]
}

/// 独立全屏设置路由栈纯状态转换策略：供 `AppRouter` 与回归单元测试共用单一真源。
public enum SettingsNavigationStackPolicy {
    /// 推入独立设置根页：若当前栈顶已是设置根页则不重复入栈。
    public static func pushingSettingsRoot<Route: Equatable>(
        into stack: [Route],
        settingsRoot: Route
    ) -> [Route] {
        guard stack.last != settingsRoot else { return stack }
        return stack + [settingsRoot]
    }

    /// 专注模式关闭社区功能时迁移当前正在浏览的设置子栈：
    /// - 无论是否迁移，先从回退标签已有栈中移除所有依赖社区的路由；
    /// - 仅当原激活标签属于社区标签且其栈中包含 `settingsRoot` 时，截取自最后一个 `settingsRoot` 起的非社区后缀；
    /// - 若回退标签原本已含 `settingsRoot` 则截断旧设置链后再拼接新后缀，防止把用户踢出设置页或产生重复设置链。
    public static func migratingSettingsSubstackOnCommunityDisabled<Route: Equatable>(
        activeTabStack: [Route],
        activeTabRequiresCommunity: Bool,
        fallbackTabStack: [Route],
        settingsRoot: Route,
        requiresCommunity: (Route) -> Bool
    ) -> [Route] {
        var sanitizedFallback = fallbackTabStack.filter { !requiresCommunity($0) }
        guard activeTabRequiresCommunity,
              let settingsIndex = activeTabStack.lastIndex(of: settingsRoot) else {
            return sanitizedFallback
        }
        let preservedTail = activeTabStack[settingsIndex...].filter { !requiresCommunity($0) }
        guard !preservedTail.isEmpty else {
            return sanitizedFallback
        }
        if let existingSettingsIndex = sanitizedFallback.lastIndex(of: settingsRoot) {
            sanitizedFallback.removeSubrange(existingSettingsIndex...)
        }
        sanitizedFallback.append(contentsOf: preservedTail)
        return sanitizedFallback
    }
}
