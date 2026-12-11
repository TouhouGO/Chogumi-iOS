import Foundation
import SwiftUI

/// 原生表单单行文本输入框的配置参数（跨平台纯值结构，可在 macOS 单测中直接校验字段配置契约）。
public struct ChogumiFormFieldConfiguration: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case email
        case password(isRevealed: Bool)
        case captcha
        case accessToken
        case proxyHost
        case proxyPort
        case proxyUsername
    }

    public let isSecureTextEntry: Bool
    public let disablesPredictiveTraits: Bool
    public let usesMonospacedDigits: Bool
    public let suppressesPasswordAutoFill: Bool

    public init(
        isSecureTextEntry: Bool,
        disablesPredictiveTraits: Bool,
        usesMonospacedDigits: Bool = false,
        suppressesPasswordAutoFill: Bool = false
    ) {
        self.isSecureTextEntry = isSecureTextEntry
        self.disablesPredictiveTraits = disablesPredictiveTraits
        self.usesMonospacedDigits = usesMonospacedDigits
        self.suppressesPasswordAutoFill = suppressesPasswordAutoFill
    }

    /// 统一收口登录与代理表单全部单行凭据输入框的键盘、预测与自动填充属性：
    /// - 验证码与凭据字段禁用自动大写、自动纠错、拼写检查与行内预测，**绝不使用 `.asciiCapable` 也绝不重写 `textInputMode` 强切输入法**
    ///   （规避第三方中文输入法与 iOS 27+ 输入法控制器在 `becomeFirstResponder` / `isSecureTextEntry` 切换时的 `UIKeyboardTaskQueue` XPC 死锁）；
    /// - 凭据与密文字段（邮箱、明/密文密码、Access Token、代理用户名）统一标记 `suppressesPasswordAutoFill: true`，
    ///   在 UIKit 侧映射为 `.oneTimeCode`，以彻底阻断 iOS 27.2+ 系统密码自动填充启发式（`kb-autofill-key` / `AuthenticationServices.AutoFill`）对含密文表单配对字段的挂接与卡死（传 `nil` / `""` / `.URL` 等在实测中均会被系统启发式重新覆盖）；
    /// - 密码框始终由单一 `UITextField` 原地切换 `isSecureTextEntry`，严禁双框 `ZStack` 并存。
    public static func resolve(_ kind: Kind) -> Self {
        switch kind {
        case .email:
            Self(
                isSecureTextEntry: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        case .password(let isRevealed):
            Self(
                isSecureTextEntry: !isRevealed,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        case .captcha:
            Self(
                isSecureTextEntry: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: false
            )
        case .accessToken:
            Self(
                isSecureTextEntry: true,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        case .proxyHost:
            Self(
                isSecureTextEntry: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: false
            )
        case .proxyPort:
            Self(
                isSecureTextEntry: false,
                disablesPredictiveTraits: true,
                usesMonospacedDigits: true,
                suppressesPasswordAutoFill: false
            )
        case .proxyUsername:
            Self(
                isSecureTextEntry: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        }
    }
}

/// 单行原生表单输入框的跨平台尺寸解析：
/// - 水平方向保留有限宽度或 `.infinity` 贪婪扩张（保持 `HStack` 内输入框占满剩余宽度）；
/// - 竖直方向严格过滤 `.infinity` / `NaN` 等非有限提案，避免 SwiftUI 弹性探测时单行 `UITextField` 回传无限高引发容器异常或重排。
public enum ChogumiFormTextFieldLayout {
    public static func resolvedSize(
        proposedWidth: CGFloat?,
        proposedHeight: CGFloat?,
        intrinsicSize: CGSize,
        minHeight: CGFloat
    ) -> CGSize {
        let safeMinHeight = minHeight.isFinite ? max(0, minHeight) : 0
        let intrinsicWidth = intrinsicSize.width.isFinite ? max(0, intrinsicSize.width) : 0
        let intrinsicHeight = intrinsicSize.height.isFinite ? max(0, intrinsicSize.height) : 0
        let naturalHeight = max(safeMinHeight, ceil(intrinsicHeight))

        let resolvedWidth: CGFloat = if let proposedWidth, proposedWidth.isFinite {
            max(0, proposedWidth)
        } else if proposedWidth == .infinity {
            .infinity
        } else {
            intrinsicWidth
        }

        let resolvedHeight: CGFloat = if let proposedHeight, proposedHeight.isFinite {
            max(safeMinHeight, proposedHeight)
        } else {
            naturalHeight
        }

        return CGSize(width: resolvedWidth, height: resolvedHeight)
    }
}

/// 明密文原地切换前固化输入法预编辑文本（`unmarkText()`）后的跨帧同步凭据：
/// - `updateUIView` 内禁止同步回写 SwiftUI `@Binding`，因此记录切换当帧尚未刷新的 `staleBindingText` 与新固化文本 `committedText`；
/// - 在下一主运行循环完成回写前阻止旧 `Binding` 反向覆盖 `UITextField.text`，若外部主动重置 `Binding` 则立即放行新值。
public struct ChogumiFormPendingCompositionCommit: Equatable, Sendable {
    public let staleBindingText: String
    public let committedText: String

    public init(staleBindingText: String, committedText: String) {
        self.staleBindingText = staleBindingText
        self.committedText = committedText
    }
}

public enum ChogumiFormTextSyncDecision: Equatable, Sendable {
    case keepFieldText(clearPendingCommit: Bool)
    case applyBindingToField(String)
}

public enum ChogumiFormTextSyncPolicy {
    public static func resolveDownwardSync(
        fieldText: String,
        bindingText: String,
        hasMarkedText: Bool,
        pendingCommit: ChogumiFormPendingCompositionCommit?
    ) -> ChogumiFormTextSyncDecision {
        if hasMarkedText {
            return .keepFieldText(clearPendingCommit: false)
        }
        if let pendingCommit {
            if bindingText == pendingCommit.committedText {
                return fieldText == bindingText
                    ? .keepFieldText(clearPendingCommit: true)
                    : .applyBindingToField(bindingText)
            }
            if bindingText == pendingCommit.staleBindingText {
                return .keepFieldText(clearPendingCommit: false)
            }
            return fieldText == bindingText
                ? .keepFieldText(clearPendingCommit: true)
                : .applyBindingToField(bindingText)
        }
        return fieldText == bindingText
            ? .keepFieldText(clearPendingCommit: false)
            : .applyBindingToField(bindingText)
    }
}

#if canImport(UIKit)
import UIKit

extension ChogumiFormFieldConfiguration {
    /// 解析实际应用到 `UITextField` 的 `UITextContentType`：
    /// 凭据与密文字段统一落到 `.oneTimeCode` 以彻底抑制 iOS 27.2+ 密码自动填充启发式挂载。
    public func resolvedTextContentType(requested: UITextContentType?) -> UITextContentType? {
        suppressesPasswordAutoFill ? .oneTimeCode : requested
    }
}

/// 轻量级非 `@Observable` 的原生 `UITextField` 焦点组：
/// - 用户点按输入框由 UIKit `UITextField` 原生接管 First Responder，零 SwiftUI `@FocusState` 双向协调重入；
/// - 仅在键盘回车跳下一项（`focus(_:)`）或显式收起键盘（`resignAll()`）时单向调用 UIKit；
/// - 活跃状态回调经下一主运行循环异步派发，确保 `UIKeyboardTaskQueue` 与第三方输入法 XPC 握手在零 SwiftUI 重排干扰下完成。
@MainActor
public final class ChogumiFormFocusGroup<FieldID: Hashable> {
    private final class WeakBox {
        weak var field: UITextField?
        init(_ field: UITextField) {
            self.field = field
        }
    }

    private var boxes: [FieldID: WeakBox] = [:]
    private var lastReportedHasResponder = false
    private var notificationScheduled = false

    public var onActiveFocusChanged: (@MainActor (Bool) -> Void)?

    public init() {}

    func register(_ textField: UITextField, for id: FieldID) {
        boxes[id] = WeakBox(textField)
    }

    func unregister(_ textField: UITextField, for id: FieldID) {
        if boxes[id]?.field === textField {
            boxes[id] = nil
        }
        scheduleActiveResponderNotification()
    }

    public var activeField: FieldID? {
        for (id, box) in boxes where box.field?.isFirstResponder == true {
            return id
        }
        return nil
    }

    public var hasActiveResponder: Bool {
        activeField != nil
    }

    public var activeWindow: UIWindow? {
        for box in boxes.values {
            if let window = box.field?.window {
                return window
            }
        }
        return nil
    }

    public func focus(_ id: FieldID) {
        guard let target = boxes[id]?.field else { return }
        DispatchQueue.main.async { [weak target] in
            guard let target, target.window != nil else { return }
            _ = target.becomeFirstResponder()
        }
    }

    public func resignAll() {
        var resignedAny = false
        for box in boxes.values {
            if let field = box.field, field.isFirstResponder {
                field.resignFirstResponder()
                resignedAny = true
            }
        }
        if !resignedAny {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        }
        scheduleActiveResponderNotification()
    }

    func noteResponderTransition() {
        scheduleActiveResponderNotification()
    }

    private func scheduleActiveResponderNotification() {
        guard !notificationScheduled else { return }
        notificationScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.notificationScheduled = false
            let current = self.hasActiveResponder
            if current != self.lastReportedHasResponder {
                self.lastReportedHasResponder = current
                self.onActiveFocusChanged?(current)
            }
        }
    }
}

/// 支持全高触控内边距与原地无损明密文切换的原生 `UITextField`（严禁重写 `textInputMode` 或同步查询 `activeInputModes` 强切输入法）。
public final class ChogumiPassthroughTextField: UITextField {
    var horizontalInsets: UIEdgeInsets = .zero {
        didSet {
            if oldValue != horizontalInsets {
                setNeedsLayout()
            }
        }
    }

    override public func textRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: horizontalInsets)
    }

    override public func editingRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: horizontalInsets)
    }

    override public func placeholderRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: horizontalInsets)
    }

    /// 在同一 `UITextField` 实例上原地切换 `isSecureTextEntry`，保留已输入文本与光标位置，
    /// 清除聚焦态明文切回密文时的 `clearsOnInsertion` 副作用，全程不销毁视图、不切换响应者。
    func applySecureTextEntry(_ secure: Bool, performSilently: (() -> Void) -> Void) {
        guard isSecureTextEntry != secure else { return }
        performSilently {
            let existingText = text ?? ""
            let selectionOffsets: (start: Int, length: Int)? = selectedTextRange.map { range in
                let start = offset(from: beginningOfDocument, to: range.start)
                let length = offset(from: range.start, to: range.end)
                return (start, length)
            }
            isSecureTextEntry = secure
            if secure, isFirstResponder, !existingText.isEmpty {
                text = ""
                insertText(existingText)
                restoreSelectionOffsets(selectionOffsets)
            } else if text != existingText {
                text = existingText
                restoreSelectionOffsets(selectionOffsets)
            }
        }
    }

    private func restoreSelectionOffsets(_ offsets: (start: Int, length: Int)?) {
        guard let offsets,
              let startPos = position(from: beginningOfDocument, offset: offsets.start),
              let endPos = position(from: startPos, offset: offsets.length),
              let restoredRange = textRange(from: startPos, to: endPos) else {
            return
        }
        selectedTextRange = restoredRange
    }
}

/// 登录与网络代理表单共用的单一实例原生 UIKit 文本输入框：
/// - 彻底消除 SwiftUI `SecureField` + `TextField` 双框 `ZStack`、`@FocusState` 多框重入协调与外层 `.onTapGesture` 抢焦；
/// - 严格保护 `markedTextRange != nil` 第三方中文输入法预编辑组合态，杜绝 `UIKeyboardTaskQueue` XPC 握手死锁。
public struct ChogumiFormTextField<FieldID: Hashable>: UIViewRepresentable {
    @Binding private var text: String
    private let prompt: String
    private let fieldID: FieldID
    private let focusGroup: ChogumiFormFocusGroup<FieldID>
    private let configuration: ChogumiFormFieldConfiguration
    private let keyboardType: UIKeyboardType
    private let textContentType: UITextContentType?
    private let returnKeyType: UIReturnKeyType
    private let textAlignment: NSTextAlignment
    private let leadingInset: CGFloat
    private let trailingInset: CGFloat
    private let minHeight: CGFloat
    private let accessibilityLabelText: String?
    private let onEditingBegan: (@MainActor () -> Void)?
    private let onEditingEnded: (@MainActor () -> Void)?
    private let onReturn: (@MainActor () -> Void)?

    public init(
        text: Binding<String>,
        prompt: String,
        fieldID: FieldID,
        focusGroup: ChogumiFormFocusGroup<FieldID>,
        configuration: ChogumiFormFieldConfiguration,
        keyboardType: UIKeyboardType = .default,
        textContentType: UITextContentType? = nil,
        returnKeyType: UIReturnKeyType = .default,
        textAlignment: NSTextAlignment = .left,
        leadingInset: CGFloat = 0,
        trailingInset: CGFloat = 0,
        minHeight: CGFloat = ChogumiControlMetrics.primaryButtonMinHeight,
        accessibilityLabel: String? = nil,
        onEditingBegan: (@MainActor () -> Void)? = nil,
        onEditingEnded: (@MainActor () -> Void)? = nil,
        onReturn: (@MainActor () -> Void)? = nil
    ) {
        self._text = text
        self.prompt = prompt
        self.fieldID = fieldID
        self.focusGroup = focusGroup
        self.configuration = configuration
        self.keyboardType = keyboardType
        self.textContentType = textContentType
        self.returnKeyType = returnKeyType
        self.textAlignment = textAlignment
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
        self.minHeight = minHeight
        self.accessibilityLabelText = accessibilityLabel
        self.onEditingBegan = onEditingBegan
        self.onEditingEnded = onEditingEnded
        self.onReturn = onReturn
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> ChogumiPassthroughTextField {
        let textField = ChogumiPassthroughTextField(frame: .zero)
        textField.borderStyle = .none
        textField.backgroundColor = .clear
        textField.adjustsFontForContentSizeCategory = true
        textField.clearButtonMode = .never
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        textField.delegate = context.coordinator
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.handleEditingChanged(_:)),
            for: .editingChanged
        )
        focusGroup.register(textField, for: fieldID)
        applyProperties(to: textField, context: context, isInitialMount: true)
        return textField
    }

    public func updateUIView(_ uiView: ChogumiPassthroughTextField, context: Context) {
        context.coordinator.parent = self
        focusGroup.register(uiView, for: fieldID)
        applyProperties(to: uiView, context: context, isInitialMount: false)
    }

    public static func dismantleUIView(_ uiView: ChogumiPassthroughTextField, coordinator: Coordinator) {
        coordinator.invalidateDeferredCallbacks()
        coordinator.parent.focusGroup.unregister(uiView, for: coordinator.parent.fieldID)
    }

    public func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: ChogumiPassthroughTextField,
        context: Context
    ) -> CGSize? {
        ChogumiFormTextFieldLayout.resolvedSize(
            proposedWidth: proposal.width,
            proposedHeight: proposal.height,
            intrinsicSize: uiView.intrinsicContentSize,
            minHeight: minHeight
        )
    }

    private func applyProperties(
        to textField: ChogumiPassthroughTextField,
        context: Context,
        isInitialMount: Bool
    ) {
        let env = context.environment
        let inkPrimary = Self.resolveUIColor(ChogumiColors.inkPrimary, in: env)
        let inkTertiary = Self.resolveUIColor(ChogumiColors.inkTertiary, in: env)
        let accent = Self.resolveUIColor(ChogumiColors.accent, in: env)
        let resolvedFont = Self.resolveBodyFont(monospacedDigits: configuration.usesMonospacedDigits)

        textField.horizontalInsets = UIEdgeInsets(
            top: 0,
            left: leadingInset,
            bottom: 0,
            right: trailingInset
        )
        if textField.font != resolvedFont {
            textField.font = resolvedFont
        }
        if textField.textColor != inkPrimary {
            textField.textColor = inkPrimary
        }
        if textField.tintColor != accent {
            textField.tintColor = accent
        }
        if textField.textAlignment != textAlignment {
            textField.textAlignment = textAlignment
        }

        if context.coordinator.lastPrompt != prompt
            || context.coordinator.lastPlaceholderColor != inkTertiary
            || context.coordinator.lastPlaceholderFont != resolvedFont {
            context.coordinator.lastPrompt = prompt
            context.coordinator.lastPlaceholderColor = inkTertiary
            context.coordinator.lastPlaceholderFont = resolvedFont
            textField.attributedPlaceholder = NSAttributedString(
                string: prompt,
                attributes: [
                    .foregroundColor: inkTertiary,
                    .font: resolvedFont,
                ]
            )
        }

        let resolvedAccessibilityLabel = accessibilityLabelText ?? prompt
        if textField.accessibilityLabel != resolvedAccessibilityLabel {
            textField.accessibilityLabel = resolvedAccessibilityLabel
        }

        var needsInputReload = false
        if textField.keyboardType != keyboardType {
            textField.keyboardType = keyboardType
            needsInputReload = true
        }
        let targetTextContentType = configuration.resolvedTextContentType(requested: textContentType)
        if textField.textContentType != targetTextContentType {
            textField.textContentType = targetTextContentType
            needsInputReload = true
        }
        if textField.returnKeyType != returnKeyType {
            textField.returnKeyType = returnKeyType
            needsInputReload = true
        }

        if configuration.disablesPredictiveTraits {
            if textField.autocapitalizationType != .none {
                textField.autocapitalizationType = .none
            }
            if textField.autocorrectionType != .no {
                textField.autocorrectionType = .no
            }
            if textField.spellCheckingType != .no {
                textField.spellCheckingType = .no
            }
            if textField.smartQuotesType != .no {
                textField.smartQuotesType = .no
            }
            if textField.smartDashesType != .no {
                textField.smartDashesType = .no
            }
            if textField.smartInsertDeleteType != .no {
                textField.smartInsertDeleteType = .no
            }
            if textField.inlinePredictionType != .no {
                textField.inlinePredictionType = .no
            }
        } else {
            if textField.autocapitalizationType != .sentences {
                textField.autocapitalizationType = .sentences
            }
            if textField.autocorrectionType != .default {
                textField.autocorrectionType = .default
            }
            if textField.spellCheckingType != .default {
                textField.spellCheckingType = .default
            }
            if textField.smartQuotesType != .default {
                textField.smartQuotesType = .default
            }
            if textField.smartDashesType != .default {
                textField.smartDashesType = .default
            }
            if textField.smartInsertDeleteType != .default {
                textField.smartInsertDeleteType = .default
            }
            if textField.inlinePredictionType != .default {
                textField.inlinePredictionType = .default
            }
        }

        if isInitialMount {
            textField.isSecureTextEntry = configuration.isSecureTextEntry
        } else {
            if textField.isSecureTextEntry != configuration.isSecureTextEntry,
               textField.markedTextRange != nil {
                context.coordinator.commitMarkedTextBeforeSecureToggle(
                    on: textField,
                    currentBindingText: text
                )
            }
            textField.applySecureTextEntry(configuration.isSecureTextEntry) { work in
                context.coordinator.performProgrammaticMutation(work)
            }
        }

        // 第三方输入法拼音预编辑组合期间（markedTextRange != nil）及明密文切换刚固化预编辑文本待回写期间，
        // 严禁从外部旧 Binding 反向覆写 textField.text。
        switch ChogumiFormTextSyncPolicy.resolveDownwardSync(
            fieldText: textField.text ?? "",
            bindingText: text,
            hasMarkedText: textField.markedTextRange != nil,
            pendingCommit: context.coordinator.pendingCompositionCommit
        ) {
        case .keepFieldText(let clearPendingCommit):
            if clearPendingCommit {
                context.coordinator.pendingCompositionCommit = nil
            }
        case .applyBindingToField(let resolvedText):
            context.coordinator.pendingCompositionCommit = nil
            context.coordinator.performProgrammaticMutation {
                textField.text = resolvedText
            }
        }

        if !isInitialMount, needsInputReload, textField.isFirstResponder {
            context.coordinator.scheduleDeferredInputViewReload(on: textField)
        }
    }

    private static func resolveUIColor(_ color: Color, in environment: EnvironmentValues) -> UIColor {
        let resolved = color.resolve(in: environment)
        return UIColor(
            red: CGFloat(resolved.red),
            green: CGFloat(resolved.green),
            blue: CGFloat(resolved.blue),
            alpha: CGFloat(resolved.opacity)
        )
    }

    private static func resolveBodyFont(monospacedDigits: Bool) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: .body)
        guard monospacedDigits else { return base }
        let descriptor = base.fontDescriptor.addingAttributes([
            .featureSettings: [
                [
                    UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                    UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
                ],
            ],
        ])
        return UIFont(descriptor: descriptor, size: 0)
    }

    @MainActor
    public final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: ChogumiFormTextField
        var lastPrompt: String?
        var lastPlaceholderColor: UIColor?
        var lastPlaceholderFont: UIFont?
        var pendingCompositionCommit: ChogumiFormPendingCompositionCommit?
        private var isProgrammaticMutation = false
        private var isDismantled = false
        private var isInputReloadScheduled = false

        init(parent: ChogumiFormTextField) {
            self.parent = parent
        }

        func invalidateDeferredCallbacks() {
            isDismantled = true
            isInputReloadScheduled = false
        }

        func scheduleDeferredInputViewReload(on textField: UITextField) {
            guard !isDismantled, !isInputReloadScheduled else { return }
            isInputReloadScheduled = true
            DispatchQueue.main.async { [weak self, weak textField] in
                guard let self else { return }
                self.isInputReloadScheduled = false
                guard !self.isDismantled,
                      let textField,
                      textField.isFirstResponder,
                      textField.window != nil else {
                    return
                }
                textField.reloadInputViews()
            }
        }

        func performProgrammaticMutation(_ body: () -> Void) {
            let previous = isProgrammaticMutation
            isProgrammaticMutation = true
            defer { isProgrammaticMutation = previous }
            body()
        }

        func commitMarkedTextBeforeSecureToggle(
            on textField: UITextField,
            currentBindingText: String
        ) {
            performProgrammaticMutation {
                textField.unmarkText()
            }
            let committed = textField.text ?? ""
            guard committed != currentBindingText else {
                pendingCompositionCommit = nil
                return
            }
            pendingCompositionCommit = ChogumiFormPendingCompositionCommit(
                staleBindingText: currentBindingText,
                committedText: committed
            )
            DispatchQueue.main.async { [weak self, weak textField] in
                self?.flushPendingCompositionCommit(on: textField)
            }
        }

        private func flushPendingCompositionCommit(on textField: UITextField?) {
            guard !isDismantled, let pending = pendingCompositionCommit else { return }
            pendingCompositionCommit = nil
            guard parent.text == pending.staleBindingText else { return }
            parent.text = pending.committedText
            let accepted = parent.text
            if let textField,
               textField.markedTextRange == nil,
               (textField.text ?? "") != accepted {
                performProgrammaticMutation {
                    textField.text = accepted
                }
            }
        }

        private func synchronizeCommittedTextImmediately(from textField: UITextField) {
            if textField.markedTextRange != nil {
                performProgrammaticMutation {
                    textField.unmarkText()
                }
            }
            pendingCompositionCommit = nil
            let finalValue = textField.text ?? ""
            if parent.text != finalValue {
                parent.text = finalValue
            }
            let accepted = parent.text
            if textField.markedTextRange == nil, (textField.text ?? "") != accepted {
                performProgrammaticMutation {
                    textField.text = accepted
                }
            }
        }

        @objc func handleEditingChanged(_ sender: UITextField) {
            guard !isProgrammaticMutation else { return }
            guard sender.markedTextRange == nil else { return }
            pendingCompositionCommit = nil
            let current = sender.text ?? ""
            if parent.text != current {
                parent.text = current
                let accepted = parent.text
                if sender.markedTextRange == nil, (sender.text ?? "") != accepted {
                    performProgrammaticMutation {
                        sender.text = accepted
                    }
                }
            }
        }

        public func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.focusGroup.noteResponderTransition()
            parent.onEditingBegan?()
        }

        public func textFieldDidEndEditing(_ textField: UITextField) {
            if !isProgrammaticMutation {
                synchronizeCommittedTextImmediately(from: textField)
            }
            parent.focusGroup.noteResponderTransition()
            parent.onEditingEnded?()
            if textField.markedTextRange == nil, (textField.text ?? "") != parent.text {
                performProgrammaticMutation {
                    textField.text = parent.text
                }
            }
        }

        public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            if !isProgrammaticMutation {
                synchronizeCommittedTextImmediately(from: textField)
            }
            if let onReturn = parent.onReturn {
                onReturn()
            } else {
                textField.resignFirstResponder()
            }
            return false
        }
    }
}
#endif
