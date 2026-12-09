import SwiftUI

@MainActor
private final class SafeOptionalBindingBox<Value> {
    var lastValue: Value

    init(_ value: Value) {
        self.lastValue = value
    }
}

public extension Binding {
    /// 将可选草稿绑定安全投影为非可选 `Binding<Value>`，避免 SwiftUI 内置 `Binding(_:)`
    /// （底层 `BindingOperations.ForceUnwrapping`）在 `.sheet` 退场动画期间源值置 `nil` 时触发 `EXC_BREAKPOINT` 崩溃。
    ///
    /// - 源值非空时正常读写并同步更新最近快照；
    /// - 源值置 `nil` 后读取返回最近非空快照，保证退场动画帧稳定渲染不闪烁；
    /// - 源值置 `nil` 后写入静默忽略，防止控件失焦回调复活已清空状态。
    @MainActor
    static func chogumiUnwrapped(
        _ source: Binding<Value?>,
        fallback: @autoclosure () -> Value
    ) -> Binding<Value> {
        let box = SafeOptionalBindingBox(source.wrappedValue ?? fallback())
        return Binding<Value>(
            get: {
                if let current = source.wrappedValue {
                    box.lastValue = current
                    return current
                }
                return box.lastValue
            },
            set: { newValue in
                guard source.wrappedValue != nil else { return }
                box.lastValue = newValue
                source.wrappedValue = newValue
            }
        )
    }
}
