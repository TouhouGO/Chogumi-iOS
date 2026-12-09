import ChogumiModel
import SwiftUI

/// BBCode 块级插件协议：将正文中符合社区组件约定格式的块（如 `[list]`）整块替换为独立插件视图。
///
/// 架构隔离原则：
/// - `BBCodeView` 核心渲染器只认标准 BBCode，绝不硬编码任何站点第三方/用户自制社区组件格式；
/// - 社区组件以独立插件模组实现并经 `@Environment(\.chogumiBBCodeBlockPlugin)` 或 `blockPlugin:` 注入；
/// - 插件返回 `nil` 时退回标准 BBCode 渲染，绝不吞掉内容；引用块 `[quote]` 内的子块不交给插件处理。
public protocol BBCodeBlockPlugin: Sendable {
    /// 识别顶层 `[list]` 节点项列表；认领成功返回独占一行的插件块，否则返回 `nil` 照常按列表渲染。
    func claim(listItems: [[BBCodeNode]]) -> BBCodePluginBlock?
}

/// 插件认领后的不可变渲染块（凭稳定 `id` 参与 `Equatable` / `Hashable` 比较，数据变化时自动重绘）。
public struct BBCodePluginBlock: Sendable, Equatable, Hashable {
    public let id: String
    private let render: @MainActor @Sendable () -> AnyView

    public init<Content: View>(
        id: String,
        @ViewBuilder content: @escaping @MainActor @Sendable () -> Content
    ) {
        self.id = id
        self.render = { AnyView(content()) }
    }

    @MainActor
    public func makeView() -> AnyView {
        render()
    }

    public static func == (lhs: BBCodePluginBlock, rhs: BBCodePluginBlock) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// 类型擦除后的块级插件包装，便于经 SwiftUI `EnvironmentValues` 向下注入或串联多个社区组件插件。
public struct AnyBBCodeBlockPlugin: BBCodeBlockPlugin {
    private let claimBlock: @Sendable ([[BBCodeNode]]) -> BBCodePluginBlock?

    public init<P: BBCodeBlockPlugin>(_ plugin: P) {
        self.claimBlock = { items in
            plugin.claim(listItems: items)
        }
    }

    /// 按声明顺序串联多个社区组件插件，首个认领成功者生效。
    public init(chain plugins: [AnyBBCodeBlockPlugin]) {
        self.claimBlock = { items in
            for plugin in plugins {
                if let claimed = plugin.claim(listItems: items) {
                    return claimed
                }
            }
            return nil
        }
    }

    public func claim(listItems: [[BBCodeNode]]) -> BBCodePluginBlock? {
        claimBlock(listItems)
    }
}

public extension EnvironmentValues {
    /// 当前正文可用的 BBCode 块级插件（如贴贴投票模组）；未注入时所有块按标准 BBCode 渲染。
    @Entry var chogumiBBCodeBlockPlugin: AnyBBCodeBlockPlugin? = nil
}
