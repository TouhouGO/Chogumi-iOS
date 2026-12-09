import SwiftUI

// MARK: - 主操作按钮样式与组件

/// 全应用统一的主操作胶囊按钮样式（`>= 44pt` 高、`>= 148pt` 最小宽或撑满、连续按压反馈）。
public struct ChogumiPrimaryButtonStyle: ButtonStyle {
    public enum Variant: Sendable, Equatable, Hashable {
        case glassProminent
        case solidAccent
        case solidInk
    }

    public let variant: Variant
    public let expands: Bool

    public init(variant: Variant = .glassProminent, expands: Bool = false) {
        self.variant = variant
        self.expands = expands
    }

    public func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration, variant: variant, expands: expands)
    }
}

private struct PrimaryButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: ChogumiPrimaryButtonStyle.Variant
    let expands: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private var foregroundColor: Color {
        switch variant {
        case .glassProminent:
            // 半透明液态玻璃在纯黑深色底上需维持高对比白字前景，避免深色 onAccent 发暗。
            Color.white
        case .solidAccent:
            ChogumiColors.onAccent
        case .solidInk:
            ChogumiColors.canvas
        }
    }

    private var usesNativeGlassFeedback: Bool {
        variant == .glassProminent
    }

    private var pressScale: CGFloat {
        guard !usesNativeGlassFeedback, !reduceMotion, isEnabled, configuration.isPressed else {
            return 1.0
        }
        return ChogumiControlMetrics.pressedButtonScale
    }

    private var contentOpacity: Double {
        guard isEnabled else { return ChogumiControlMetrics.disabledButtonOpacity }
        guard !usesNativeGlassFeedback, configuration.isPressed else { return 1.0 }
        return reduceMotion
            ? ChogumiControlMetrics.reducedMotionPressedButtonOpacity
            : ChogumiControlMetrics.pressedButtonOpacity
    }

    var body: some View {
        PrimaryButtonSurface(variant: variant, isEnabled: isEnabled) {
            configuration.label
                .font(ChogumiTypography.actionPrimary)
                .foregroundStyle(foregroundColor)
                .tint(foregroundColor)
                .multilineTextAlignment(.center)
                .padding(.horizontal, ChogumiControlMetrics.primaryButtonHorizontalPadding)
                .padding(.vertical, ChogumiControlMetrics.primaryButtonVerticalPadding)
                .frame(
                    minWidth: expands ? nil : ChogumiControlMetrics.primaryButtonMinWidth,
                    maxWidth: expands ? .infinity : nil,
                    minHeight: ChogumiControlMetrics.primaryButtonMinHeight
                )
        }
        .contentShape(.capsule)
        .scaleEffect(pressScale)
        .opacity(contentOpacity)
        .animation(
            usesNativeGlassFeedback
                ? nil
                : ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: configuration.isPressed
        )
    }
}

private struct PrimaryButtonSurface<Content: View>: View {
    let variant: ChogumiPrimaryButtonStyle.Variant
    let isEnabled: Bool
    let content: () -> Content

    init(
        variant: ChogumiPrimaryButtonStyle.Variant,
        isEnabled: Bool,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.variant = variant
        self.isEnabled = isEnabled
        self.content = content
    }

    var body: some View {
        switch variant {
        case .glassProminent:
            content()
                .glassEffect(.regular.tint(ChogumiColors.accent).interactive(isEnabled), in: .capsule)
        case .solidAccent:
            content()
                .background(ChogumiColors.accent, in: .capsule)
        case .solidInk:
            content()
                .background(ChogumiColors.inkPrimary, in: .capsule)
        }
    }
}

/// 统一主操作按钮：收口主 CTA 的字阶、高度、最小宽度与液态玻璃/实心变体。
public struct ChogumiPrimaryButton<Label: View>: View {
    private let variant: ChogumiPrimaryButtonStyle.Variant
    private let expands: Bool
    private let action: @MainActor () -> Void
    private let label: () -> Label

    public init(
        variant: ChogumiPrimaryButtonStyle.Variant = .glassProminent,
        expands: Bool = false,
        action: @escaping @MainActor () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.variant = variant
        self.expands = expands
        self.action = action
        self.label = label
    }

    public var body: some View {
        Button(action: action, label: label)
            .buttonStyle(ChogumiPrimaryButtonStyle(variant: variant, expands: expands))
    }
}

public extension ChogumiPrimaryButton where Label == SwiftUI.Label<Text, Image> {
    /// 全局按钮语义图标优先规则：带文字说明的主操作按钮必须配语义 SF Symbol，禁止纯文字按钮。
    init(
        _ title: String,
        systemImage: String,
        variant: ChogumiPrimaryButtonStyle.Variant = .glassProminent,
        expands: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(variant: variant, expands: expands, action: action) {
            SwiftUI.Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }
}

// MARK: - 次级操作按钮样式与组件

/// 全应用统一的次级操作胶囊按钮样式（`36pt` 视觉胶囊，内嵌 `>= 44pt` 命中热区）。
public struct ChogumiSecondaryButtonStyle: ButtonStyle {
    public enum Variant: Sendable, Equatable, Hashable {
        case glass
        case surfacePill
    }

    public let variant: Variant
    public let expands: Bool

    public init(variant: Variant = .glass, expands: Bool = false) {
        self.variant = variant
        self.expands = expands
    }

    public func makeBody(configuration: Configuration) -> some View {
        SecondaryButtonBody(configuration: configuration, variant: variant, expands: expands)
    }
}

private struct SecondaryButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: ChogumiSecondaryButtonStyle.Variant
    let expands: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private var usesNativeGlassFeedback: Bool {
        variant == .glass
    }

    private var pressScale: CGFloat {
        guard !usesNativeGlassFeedback, !reduceMotion, isEnabled, configuration.isPressed else {
            return 1.0
        }
        return ChogumiControlMetrics.pressedButtonScale
    }

    private var contentOpacity: Double {
        guard isEnabled else { return ChogumiControlMetrics.disabledButtonOpacity }
        guard !usesNativeGlassFeedback, configuration.isPressed else { return 1.0 }
        return reduceMotion
            ? ChogumiControlMetrics.reducedMotionPressedButtonOpacity
            : ChogumiControlMetrics.pressedButtonOpacity
    }

    var body: some View {
        SecondaryButtonSurface(variant: variant, isEnabled: isEnabled) {
            configuration.label
                .font(ChogumiTypography.actionSecondary)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .tint(ChogumiColors.inkPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, ChogumiControlMetrics.secondaryButtonHorizontalPadding)
                .padding(.vertical, ChogumiControlMetrics.secondaryButtonVerticalPadding)
                .frame(
                    maxWidth: expands ? .infinity : nil,
                    minHeight: ChogumiControlMetrics.secondaryButtonMinHeight
                )
        }
        .scaleEffect(pressScale)
        .opacity(contentOpacity)
        .frame(
            maxWidth: expands ? .infinity : nil,
            minHeight: ChogumiControlMetrics.secondaryButtonHitHeight
        )
        .contentShape(.capsule)
        .animation(
            usesNativeGlassFeedback
                ? nil
                : ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: configuration.isPressed
        )
    }
}

private struct SecondaryButtonSurface<Content: View>: View {
    let variant: ChogumiSecondaryButtonStyle.Variant
    let isEnabled: Bool
    let content: () -> Content

    init(
        variant: ChogumiSecondaryButtonStyle.Variant,
        isEnabled: Bool,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.variant = variant
        self.isEnabled = isEnabled
        self.content = content
    }

    var body: some View {
        switch variant {
        case .glass:
            content()
                .glassEffect(.regular.interactive(isEnabled), in: .capsule)
        case .surfacePill:
            content()
                .background {
                    Capsule()
                        .fill(ChogumiColors.surface)
                        .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
                }
        }
    }
}

/// 统一次级操作按钮：36pt 紧凑视觉胶囊配合 44pt 最小触控命中区。
public struct ChogumiSecondaryButton<Label: View>: View {
    private let variant: ChogumiSecondaryButtonStyle.Variant
    private let expands: Bool
    private let action: @MainActor () -> Void
    private let label: () -> Label

    public init(
        variant: ChogumiSecondaryButtonStyle.Variant = .glass,
        expands: Bool = false,
        action: @escaping @MainActor () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.variant = variant
        self.expands = expands
        self.action = action
        self.label = label
    }

    public var body: some View {
        Button(action: action, label: label)
            .buttonStyle(ChogumiSecondaryButtonStyle(variant: variant, expands: expands))
    }
}

public extension ChogumiSecondaryButton where Label == SwiftUI.Label<Text, Image> {
    /// 全局按钮语义图标优先规则：带文字说明的次级操作按钮必须配语义 SF Symbol，禁止纯文字按钮。
    init(
        _ title: String,
        systemImage: String,
        variant: ChogumiSecondaryButtonStyle.Variant = .glass,
        expands: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(variant: variant, expands: expands, action: action) {
            SwiftUI.Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }
}

// MARK: - 顶栏居中分段胶囊统一修饰器

public extension View {
    /// 供 `ToolbarItem(placement: .principal)` 内的原生分段 `Picker` 统一收口顶部高光净空：
    /// `UINavigationBar` 会将 `.principal` 内的 `UISegmentedControl` 固定为 `47pt` 高并居中摆放在 `44pt` 内容行（顶缘探至 `y = -1.33pt`），
    /// 导致交互式右滑返回期间被 `_UINavigationBarTransitionContextPop` 在导航栏 `bounds.minY = 0` 处水平削掉顶部高光边；
    /// 固定纵向固有高度并注入 `ChogumiSpacing.xxs`（`4pt`）顶部净空后，整枚胶囊下移 `+2pt` 完整落入 `54pt` 导航栏边界内，高光全程零裁切。
    func chogumiNavigationSegmentedPicker(width: CGFloat) -> some View {
        self
            .labelsHidden()
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width)
            .padding(.top, ChogumiSpacing.xxs)
    }
}
