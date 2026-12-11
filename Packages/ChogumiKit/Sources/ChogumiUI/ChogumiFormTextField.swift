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

    public let masksTextVisually: Bool
    public let disablesPredictiveTraits: Bool
    public let usesMonospacedDigits: Bool
    public let suppressesPasswordAutoFill: Bool

    public init(
        masksTextVisually: Bool,
        disablesPredictiveTraits: Bool,
        usesMonospacedDigits: Bool = false,
        suppressesPasswordAutoFill: Bool = false
    ) {
        self.masksTextVisually = masksTextVisually
        self.disablesPredictiveTraits = disablesPredictiveTraits
        self.usesMonospacedDigits = usesMonospacedDigits
        self.suppressesPasswordAutoFill = suppressesPasswordAutoFill
    }

    /// 统一收口登录与代理表单全部单行凭据输入框的视觉掩码、预测与自动填充属性：
    /// - 密文字段（密码、Access Token）经 `masksTextVisually` 在应用内完成圆点视觉掩码，底层 `UITextField.isSecureTextEntry`
    ///   永久保持 `false`，彻底规避 iOS 27+ 系统安全候选流（`App->InputUI->kbd` secure candidate flow）导致的跨版本输入卡死；
    /// - 验证码与凭据字段禁用自动大写、自动纠错、拼写检查、行内预测、数学表达式补全与写作工具，绝不使用 `.asciiCapable`
    ///   也绝不重写 `textInputMode` 强切输入法；
    /// - 凭据字段（邮箱、明/密文密码、Access Token、代理用户名）统一标记 `suppressesPasswordAutoFill: true`，
    ///   在 UIKit 侧映射为 `.oneTimeCode`，彻底阻断系统密码自动填充启发式挂接；
    /// - 密码框始终由单一 `UITextField` 原地切换视觉掩码与明文态，严禁双框 `ZStack` 并存。
    public static func resolve(_ kind: Kind) -> Self {
        switch kind {
        case .email:
            Self(
                masksTextVisually: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        case .password(let isRevealed):
            Self(
                masksTextVisually: !isRevealed,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        case .captcha:
            Self(
                masksTextVisually: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: false
            )
        case .accessToken:
            Self(
                masksTextVisually: true,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        case .proxyHost:
            Self(
                masksTextVisually: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: false
            )
        case .proxyPort:
            Self(
                masksTextVisually: false,
                disablesPredictiveTraits: true,
                usesMonospacedDigits: true,
                suppressesPasswordAutoFill: false
            )
        case .proxyUsername:
            Self(
                masksTextVisually: false,
                disablesPredictiveTraits: true,
                suppressesPasswordAutoFill: true
            )
        }
    }
}

/// 跨平台纯值密文视觉掩码缓冲引擎：
/// - 将真实明文按 Swift `Character`（扩展字形簇）1:1 映射为单 UTF-16 码元圆点（U+2022），
///   使掩码显示串的 UTF-16 偏移与 `Array(plainText)` 索引严格一一对应；
/// - 完整覆盖单段/多段插入、中间插入、退格、选区替换、粘贴清洗换行符、明密文原地切换时的选区/光标无损换算、
///   第三方中文输入法 `setMarkedText`/`unmarkText` 预编辑落字归并，以及 VoiceOver 隐私脱敏摘要。
public enum ChogumiMaskedTextBuffer {
    public struct UTF16Range: Equatable, Sendable {
        public let location: Int
        public let length: Int

        public init(location: Int, length: Int) {
            self.location = location
            self.length = length
        }
    }

    public struct EditResult: Equatable, Sendable {
        public let plainText: String
        public let displayedText: String
        /// 下一步光标位置（相对 `displayedText` 的 UTF-16 偏移）。
        public let caretUTF16Offset: Int

        public init(plainText: String, displayedText: String, caretUTF16Offset: Int) {
            self.plainText = plainText
            self.displayedText = displayedText
            self.caretUTF16Offset = caretUTF16Offset
        }
    }

    /// 密码掩码圆点字形（U+2022，固定占 1 个 UTF-16 码元，仅作密文视觉掩码而非文案分隔符）。
    public static let maskScalar: Unicode.Scalar = "\u{2022}"
    public static let maskCharacter: Character = Character(maskScalar)

    public static func maskedString(for plainText: String) -> String {
        guard !plainText.isEmpty else { return "" }
        return String(repeating: maskCharacter, count: plainText.count)
    }

    public static func displayedText(for plainText: String, masksVisually: Bool) -> String {
        masksVisually ? maskedString(for: plainText) : plainText
    }

    /// VoiceOver 在密文态下仅朗读字符数，不暴露任何明文或逐个朗读圆点符号。
    public static func accessibilityMaskedSummary(characterCount: Int) -> String? {
        guard characterCount > 0 else { return nil }
        return "\(characterCount) 个字符"
    }

    /// 单行凭据框过滤粘贴带入的换行符，避免在密文中混入不可见断行。
    public static func sanitizedSingleLineReplacement(_ replacement: String) -> String {
        guard replacement.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) else {
            return replacement
        }
        return replacement
            .replacingOccurrences(of: "\r\n", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }

    /// 将真实明文中的 UTF-16 偏移安全换算为 `Character` 索引（对多码元 emoji / 组合音标绝不越界或截断代理对）。
    public static func characterOffset(forPlainUTF16Offset utf16Offset: Int, in plainText: String) -> Int {
        let clamped = max(0, min(utf16Offset, plainText.utf16.count))
        var consumedUTF16 = 0
        var charIndex = 0
        for character in plainText {
            let charUTF16Count = character.utf16.count
            if clamped < consumedUTF16 + charUTF16Count {
                return clamped == consumedUTF16 ? charIndex : charIndex + 1
            }
            consumedUTF16 += charUTF16Count
            charIndex += 1
        }
        return charIndex
    }

    /// 将 `Character` 索引安全换算为真实明文中的 UTF-16 偏移。
    public static func plainUTF16Offset(forCharacterOffset characterOffset: Int, in plainText: String) -> Int {
        let clamped = max(0, characterOffset)
        var consumedUTF16 = 0
        var charIndex = 0
        for character in plainText {
            if charIndex == clamped { break }
            consumedUTF16 += character.utf16.count
            charIndex += 1
        }
        return consumedUTF16
    }

    /// 明密文原地切换时，将当前选区/光标在「掩码 UTF-16 偏移」与「明文 UTF-16 偏移」之间无损换算。
    public static func translateSelection(
        _ selection: UTF16Range,
        in plainText: String,
        fromMasked: Bool,
        toMasked: Bool
    ) -> UTF16Range {
        let totalChars = plainText.count
        let rawStart = max(0, selection.location)
        let rawEnd = max(rawStart, selection.location + max(0, selection.length))

        let startChar: Int = if fromMasked {
            min(rawStart, totalChars)
        } else {
            characterOffset(forPlainUTF16Offset: rawStart, in: plainText)
        }
        let endChar: Int = if fromMasked {
            min(rawEnd, totalChars)
        } else {
            characterOffset(forPlainUTF16Offset: rawEnd, in: plainText)
        }

        if toMasked {
            return UTF16Range(location: startChar, length: max(0, endChar - startChar))
        }
        let targetStart = plainUTF16Offset(forCharacterOffset: startChar, in: plainText)
        let targetEnd = plainUTF16Offset(forCharacterOffset: endChar, in: plainText)
        return UTF16Range(location: targetStart, length: max(0, targetEnd - targetStart))
    }

    /// 处理掩码态下来自 `shouldChangeCharactersInRanges` 的一次或多次区间编辑。
    public static func applyMaskedEdit(
        plainText: String,
        ranges: [UTF16Range],
        replacement: String
    ) -> EditResult {
        var chars = Array(plainText)
        guard !ranges.isEmpty else {
            let masked = maskedString(for: plainText)
            return EditResult(
                plainText: plainText,
                displayedText: masked,
                caretUTF16Offset: chars.count
            )
        }

        let normalized = normalizeRanges(ranges, upperBound: chars.count)
        let sanitizedReplacement = sanitizedSingleLineReplacement(replacement)

        // 按从后往前次序处理：先删除后续多选区，再拆出主替换区间前/后明文并拼接，
        // 基于重新分词后的 `nextPlain` 与加性 UTF-16 插入终点换算光标，避免组合音标/ZWJ 重合字形簇时错位。
        for range in normalized.dropFirst().reversed() {
            chars.removeSubrange(range.lowerBound..<range.upperBound)
        }
        let primary = normalized[0]
        let prefixString = String(chars[0..<primary.lowerBound])
        let suffixString = String(chars[primary.upperBound..<chars.count])
        let nextPlain = prefixString + sanitizedReplacement + suffixString
        let nextDisplay = maskedString(for: nextPlain)
        let insertionEndUTF16 = prefixString.utf16.count + sanitizedReplacement.utf16.count
        let nextCaret = characterOffset(forPlainUTF16Offset: insertionEndUTF16, in: nextPlain)
        return EditResult(
            plainText: nextPlain,
            displayedText: nextDisplay,
            caretUTF16Offset: nextCaret
        )
    }

    /// 归并中文/日文输入法 `setMarkedText` 落字后或直接变更 `textField.text` 产生的已提交显示文本，
    /// 保留原有前后未改动位置的真实明文，将新增片段纳入真实明文并重新生成纯圆点掩码。
    public static func reconcileCommittedMaskedDisplay(
        previousPlainText: String,
        displayedText: String,
        caretUTF16Offset: Int?
    ) -> EditResult {
        let prevChars = Array(previousPlainText)
        let dispChars = Array(displayedText)

        if let firstNonMask = dispChars.firstIndex(where: { $0 != maskCharacter }),
           let lastNonMask = dispChars.lastIndex(where: { $0 != maskCharacter }) {
            let firstScalars = dispChars[firstNonMask].unicodeScalars
            let combinesIntoPrecedingMask = firstNonMask < prevChars.count
                && firstScalars.first == maskScalar
                && firstScalars.count > 1

            let prefixMaskCount = min(
                combinesIntoPrecedingMask ? firstNonMask + 1 : firstNonMask,
                prevChars.count
            )
            let trailingRawCount = dispChars.count - 1 - lastNonMask
            let trailingMaskCount = min(trailingRawCount, max(0, prevChars.count - prefixMaskCount))

            let rawSpanString = String(dispChars[firstNonMask...lastNonMask])
            let rawInserted: String = if combinesIntoPrecedingMask {
                String(rawSpanString.unicodeScalars.dropFirst())
            } else {
                rawSpanString
            }
            let sanitizedInserted = sanitizedSingleLineReplacement(rawInserted)
            let suffixStart = prevChars.count - trailingMaskCount
            let prefixString = String(prevChars[0..<prefixMaskCount])
            let suffixString = String(prevChars[suffixStart..<prevChars.count])
            let nextPlain = prefixString + sanitizedInserted + suffixString

            let caretPlainUTF16: Int
            if let caretUTF16Offset, sanitizedInserted == rawInserted {
                let caretChar = characterOffset(
                    forPlainUTF16Offset: caretUTF16Offset,
                    in: displayedText
                )
                if caretChar <= firstNonMask {
                    caretPlainUTF16 = plainUTF16Offset(
                        forCharacterOffset: min(caretChar, prefixMaskCount),
                        in: prefixString
                    )
                } else if caretChar <= lastNonMask + 1 {
                    let spanPrefix = String(dispChars[firstNonMask..<caretChar])
                    let insertedPrefix: String = if combinesIntoPrecedingMask {
                        String(spanPrefix.unicodeScalars.dropFirst())
                    } else {
                        spanPrefix
                    }
                    caretPlainUTF16 = prefixString.utf16.count + insertedPrefix.utf16.count
                } else {
                    let suffixOffset = min(caretChar - (lastNonMask + 1), trailingMaskCount)
                    caretPlainUTF16 = prefixString.utf16.count
                        + sanitizedInserted.utf16.count
                        + plainUTF16Offset(forCharacterOffset: suffixOffset, in: suffixString)
                }
            } else {
                caretPlainUTF16 = prefixString.utf16.count + sanitizedInserted.utf16.count
            }

            let resolvedCaret = characterOffset(
                forPlainUTF16Offset: caretPlainUTF16,
                in: nextPlain
            )
            return EditResult(
                plainText: nextPlain,
                displayedText: maskedString(for: nextPlain),
                caretUTF16Offset: resolvedCaret
            )
        }

        // 显示串全部为圆点：未变化、发生删除或直接插入了圆点字符本身。
        if dispChars.count == prevChars.count {
            let caret = min(prevChars.count, max(0, caretUTF16Offset ?? prevChars.count))
            return EditResult(
                plainText: previousPlainText,
                displayedText: maskedString(for: previousPlainText),
                caretUTF16Offset: caret
            )
        }

        if dispChars.count < prevChars.count {
            let keepTotal = dispChars.count
            let caretChar = min(keepTotal, max(0, caretUTF16Offset ?? keepTotal))
            let suffixCount = keepTotal - caretChar
            let prefixString = String(prevChars[0..<caretChar])
            let suffixString = String(prevChars[(prevChars.count - suffixCount)..<prevChars.count])
            let nextPlain = prefixString + suffixString
            let resolvedCaret = characterOffset(
                forPlainUTF16Offset: prefixString.utf16.count,
                in: nextPlain
            )
            return EditResult(
                plainText: nextPlain,
                displayedText: maskedString(for: nextPlain),
                caretUTF16Offset: resolvedCaret
            )
        }

        let insertedCount = dispChars.count - prevChars.count
        let caretChar = min(dispChars.count, max(insertedCount, caretUTF16Offset ?? dispChars.count))
        let prefixCount = min(prevChars.count, max(0, caretChar - insertedCount))
        let prefixString = String(prevChars[0..<prefixCount])
        let insertedBullets = String(repeating: maskCharacter, count: insertedCount)
        let suffixString = String(prevChars[prefixCount..<prevChars.count])
        let nextPlain = prefixString + insertedBullets + suffixString
        let resolvedCaret = characterOffset(
            forPlainUTF16Offset: prefixString.utf16.count + insertedBullets.utf16.count,
            in: nextPlain
        )
        return EditResult(
            plainText: nextPlain,
            displayedText: maskedString(for: nextPlain),
            caretUTF16Offset: resolvedCaret
        )
    }

    private static func normalizeRanges(
        _ ranges: [UTF16Range],
        upperBound: Int
    ) -> [Range<Int>] {
        let clamped = ranges.map { range -> Range<Int> in
            let start = max(0, min(range.location, upperBound))
            let end = max(start, min(range.location + max(0, range.length), upperBound))
            return start..<end
        }
        .sorted { lhs, rhs in
            if lhs.lowerBound != rhs.lowerBound {
                return lhs.lowerBound < rhs.lowerBound
            }
            return lhs.upperBound < rhs.upperBound
        }

        var merged: [Range<Int>] = []
        merged.reserveCapacity(clamped.count)
        for range in clamped {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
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
/// - 在下一主运行循环完成回写前阻止旧 `Binding` 反向覆盖缓冲明文，若外部主动重置 `Binding` 则立即放行新值。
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

/// 支持全高触控内边距与应用内原地无损视觉掩码的原生 `UITextField`：
/// - 底层 `isSecureTextEntry` 永久保持 `false`，由 `ChogumiMaskedTextBuffer` 在应用内完成圆点掩码，
///   彻底规避 iOS 27+ 系统安全候选流导致的卡死，同时禁用密文态拷贝/剪切/拖拽/写作工具/三指撤销并脱敏 VoiceOver；
/// - 严禁重写 `textInputMode` 或同步查询 `activeInputModes` 强切输入法。
public final class ChogumiPassthroughTextField: UITextField {
    private static let maskedAllowedEditActions: Set<Selector> = [
        #selector(UIResponderStandardEditActions.paste(_:)),
        #selector(UIResponderStandardEditActions.select(_:)),
        #selector(UIResponderStandardEditActions.selectAll(_:)),
        #selector(UIResponderStandardEditActions.delete(_:)),
    ]

    var horizontalInsets: UIEdgeInsets = .zero {
        didSet {
            if oldValue != horizontalInsets {
                setNeedsLayout()
            }
        }
    }

    public private(set) var isVisuallyMasked: Bool = false {
        didSet {
            textDragInteraction?.isEnabled = !isVisuallyMasked
        }
    }

    var maskedCharacterCount: Int = 0

    override public var accessibilityValue: String? {
        get {
            if isVisuallyMasked {
                return ChogumiMaskedTextBuffer.accessibilityMaskedSummary(
                    characterCount: maskedCharacterCount
                )
            }
            return super.accessibilityValue
        }
        set {
            super.accessibilityValue = newValue
        }
    }

    override public var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        isVisuallyMasked ? .none : super.editingInteractionConfiguration
    }

    override public func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if isVisuallyMasked {
            guard Self.maskedAllowedEditActions.contains(action) else { return false }
            return super.canPerformAction(action, withSender: sender)
        }
        return super.canPerformAction(action, withSender: sender)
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

    /// 在同一 `UITextField` 实例上原地切换视觉掩码与明文态，按 `ChogumiMaskedTextBuffer` 无损换算光标与选区，
    /// 始终不启用 UIKit `isSecureTextEntry`、不销毁视图、不切换响应者。
    func applyVisualMasking(
        _ masked: Bool,
        plainText: String,
        preserveSelection: Bool,
        performSilently: (() -> Void) -> Void
    ) {
        let previousMasked = isVisuallyMasked
        let existingSelection = preserveSelection ? currentUTF16Selection() : nil
        let targetDisplay = ChogumiMaskedTextBuffer.displayedText(
            for: plainText,
            masksVisually: masked
        )
        isVisuallyMasked = masked
        maskedCharacterCount = plainText.count

        guard previousMasked != masked || (text ?? "") != targetDisplay else { return }

        let translatedSelection = existingSelection.map {
            ChogumiMaskedTextBuffer.translateSelection(
                $0,
                in: plainText,
                fromMasked: previousMasked,
                toMasked: masked
            )
        }

        performSilently {
            if (text ?? "") != targetDisplay {
                text = targetDisplay
            }
            if let translatedSelection {
                restoreUTF16Selection(translatedSelection)
            }
        }
        if masked {
            undoManager?.removeAllActions()
        }
    }

    func currentUTF16Selection() -> ChogumiMaskedTextBuffer.UTF16Range? {
        guard let selectedTextRange else { return nil }
        let start = offset(from: beginningOfDocument, to: selectedTextRange.start)
        let length = offset(from: selectedTextRange.start, to: selectedTextRange.end)
        return ChogumiMaskedTextBuffer.UTF16Range(location: start, length: length)
    }

    func restoreUTF16Selection(_ selection: ChogumiMaskedTextBuffer.UTF16Range) {
        guard let startPos = position(from: beginningOfDocument, offset: selection.location),
              let endPos = position(from: startPos, offset: selection.length),
              let restoredRange = textRange(from: startPos, to: endPos) else {
            return
        }
        selectedTextRange = restoredRange
    }
}

/// 登录与网络代理表单共用的单一实例原生 UIKit 文本输入框：
/// - 彻底消除 SwiftUI `SecureField` + `TextField` 双框 `ZStack`、`@FocusState` 多框重入协调与外层 `.onTapGesture` 抢焦；
/// - 底层 `isSecureTextEntry` 永久关闭，密文通过 `ChogumiMaskedTextBuffer` 原地视觉掩码，
///   彻底脱离 iOS 27+ 系统安全候选流与密码自动填充挂接，同时严格保护 `markedTextRange != nil` 第三方中文输入法预编辑组合态。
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
        textField.isSecureTextEntry = false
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
        let placeholderFont = Self.resolveBodyFont(
            monospacedDigits: configuration.usesMonospacedDigits,
            visualMaskBulletWeight: false
        )
        let textFont = Self.resolveBodyFont(
            monospacedDigits: configuration.usesMonospacedDigits,
            visualMaskBulletWeight: configuration.masksTextVisually
        )

        textField.horizontalInsets = UIEdgeInsets(
            top: 0,
            left: leadingInset,
            bottom: 0,
            right: trailingInset
        )
        if textField.font != textFont {
            textField.font = textFont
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
            || context.coordinator.lastPlaceholderFont != placeholderFont {
            context.coordinator.lastPrompt = prompt
            context.coordinator.lastPlaceholderColor = inkTertiary
            context.coordinator.lastPlaceholderFont = placeholderFont
            textField.attributedPlaceholder = NSAttributedString(
                string: prompt,
                attributes: [
                    .foregroundColor: inkTertiary,
                    .font: placeholderFont,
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
            if textField.mathExpressionCompletionType != .no {
                textField.mathExpressionCompletionType = .no
            }
            if textField.writingToolsBehavior != .none {
                textField.writingToolsBehavior = .none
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
            if textField.mathExpressionCompletionType != .default {
                textField.mathExpressionCompletionType = .default
            }
            if textField.writingToolsBehavior != .default {
                textField.writingToolsBehavior = .default
            }
        }

        if textField.isSecureTextEntry {
            textField.isSecureTextEntry = false
        }

        if isInitialMount {
            context.coordinator.plainText = text
            textField.applyVisualMasking(
                configuration.masksTextVisually,
                plainText: text,
                preserveSelection: false
            ) { work in
                context.coordinator.performProgrammaticMutation(work)
            }
        } else {
            let isTogglingMask = textField.isVisuallyMasked != configuration.masksTextVisually
            if isTogglingMask, textField.markedTextRange != nil {
                context.coordinator.commitMarkedTextBeforeMaskToggle(
                    on: textField,
                    wasMasked: textField.isVisuallyMasked,
                    currentBindingText: text
                )
            }

            // 第三方输入法拼音预编辑组合期间（markedTextRange != nil）及明密文切换刚固化预编辑文本待回写期间，
            // 严禁从外部旧 Binding 反向覆写缓冲明文与 textField.text。
            let downwardDecision = ChogumiFormTextSyncPolicy.resolveDownwardSync(
                fieldText: context.coordinator.plainText,
                bindingText: text,
                hasMarkedText: textField.markedTextRange != nil,
                pendingCommit: context.coordinator.pendingCompositionCommit
            )

            switch downwardDecision {
            case .keepFieldText(let clearPendingCommit):
                if clearPendingCommit {
                    context.coordinator.pendingCompositionCommit = nil
                }
                if isTogglingMask {
                    textField.applyVisualMasking(
                        configuration.masksTextVisually,
                        plainText: context.coordinator.plainText,
                        preserveSelection: true
                    ) { work in
                        context.coordinator.performProgrammaticMutation(work)
                    }
                } else if textField.markedTextRange == nil {
                    textField.applyVisualMasking(
                        configuration.masksTextVisually,
                        plainText: context.coordinator.plainText,
                        preserveSelection: false
                    ) { work in
                        context.coordinator.performProgrammaticMutation(work)
                    }
                }
            case .applyBindingToField(let resolvedPlainText):
                context.coordinator.pendingCompositionCommit = nil
                context.coordinator.plainText = resolvedPlainText
                textField.applyVisualMasking(
                    configuration.masksTextVisually,
                    plainText: resolvedPlainText,
                    preserveSelection: isTogglingMask
                ) { work in
                    context.coordinator.performProgrammaticMutation(work)
                }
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

    private static func resolveBodyFont(
        monospacedDigits: Bool,
        visualMaskBulletWeight: Bool
    ) -> UIFont {
        if visualMaskBulletWeight {
            let baseTraits = UITraitCollection(preferredContentSizeCategory: .large)
            let basePointSize = UIFont.preferredFont(
                forTextStyle: .body,
                compatibleWith: baseTraits
            ).pointSize
            let heavyFont = UIFont.systemFont(ofSize: basePointSize, weight: .heavy)
            return UIFontMetrics(forTextStyle: .body).scaledFont(for: heavyFont)
        }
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
        var plainText: String
        var lastPrompt: String?
        var lastPlaceholderColor: UIColor?
        var lastPlaceholderFont: UIFont?
        var pendingCompositionCommit: ChogumiFormPendingCompositionCommit?
        private var isProgrammaticMutation = false
        private var isDismantled = false
        private var isInputReloadScheduled = false

        init(parent: ChogumiFormTextField) {
            self.parent = parent
            self.plainText = parent.text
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

        func commitMarkedTextBeforeMaskToggle(
            on textField: ChogumiPassthroughTextField,
            wasMasked: Bool,
            currentBindingText: String
        ) {
            performProgrammaticMutation {
                textField.unmarkText()
            }
            let committedPlainText: String
            if wasMasked {
                let reconciled = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
                    previousPlainText: plainText,
                    displayedText: textField.text ?? "",
                    caretUTF16Offset: textField.currentUTF16Selection()?.location
                )
                committedPlainText = reconciled.plainText
                performProgrammaticMutation {
                    if (textField.text ?? "") != reconciled.displayedText {
                        textField.text = reconciled.displayedText
                    }
                    textField.restoreUTF16Selection(
                        ChogumiMaskedTextBuffer.UTF16Range(
                            location: reconciled.caretUTF16Offset,
                            length: 0
                        )
                    )
                }
            } else {
                committedPlainText = textField.text ?? ""
            }
            plainText = committedPlainText
            textField.maskedCharacterCount = committedPlainText.count
            guard committedPlainText != currentBindingText else {
                pendingCompositionCommit = nil
                return
            }
            pendingCompositionCommit = ChogumiFormPendingCompositionCommit(
                staleBindingText: currentBindingText,
                committedText: committedPlainText
            )
            DispatchQueue.main.async { [weak self, weak textField] in
                self?.flushPendingCompositionCommit(on: textField)
            }
        }

        private func flushPendingCompositionCommit(on textField: ChogumiPassthroughTextField?) {
            guard !isDismantled, let pending = pendingCompositionCommit else { return }
            pendingCompositionCommit = nil
            guard parent.text == pending.staleBindingText else { return }
            parent.text = pending.committedText
            let accepted = parent.text
            plainText = accepted
            guard let textField, textField.markedTextRange == nil else { return }
            textField.maskedCharacterCount = accepted.count
            let expectedDisplay = ChogumiMaskedTextBuffer.displayedText(
                for: accepted,
                masksVisually: parent.configuration.masksTextVisually
            )
            if (textField.text ?? "") != expectedDisplay {
                performProgrammaticMutation {
                    textField.text = expectedDisplay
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
            let passthrough = textField as? ChogumiPassthroughTextField
            let finalPlainText: String
            if parent.configuration.masksTextVisually {
                let reconciled = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
                    previousPlainText: plainText,
                    displayedText: textField.text ?? "",
                    caretUTF16Offset: passthrough?.currentUTF16Selection()?.location
                )
                finalPlainText = reconciled.plainText
            } else {
                finalPlainText = textField.text ?? ""
            }
            plainText = finalPlainText
            if parent.text != finalPlainText {
                parent.text = finalPlainText
            }
            let accepted = parent.text
            plainText = accepted
            passthrough?.maskedCharacterCount = accepted.count
            let expectedDisplay = ChogumiMaskedTextBuffer.displayedText(
                for: accepted,
                masksVisually: parent.configuration.masksTextVisually
            )
            if textField.markedTextRange == nil, (textField.text ?? "") != expectedDisplay {
                performProgrammaticMutation {
                    textField.text = expectedDisplay
                }
            }
        }

        public func textField(
            _ textField: UITextField,
            shouldChangeCharactersInRanges ranges: [NSValue],
            replacementString string: String
        ) -> Bool {
            guard parent.configuration.masksTextVisually else { return true }
            // 中文/日文输入法正在组合预编辑文本时放行，待落字（markedTextRange == nil）后由 handleEditingChanged 归并掩码。
            guard textField.markedTextRange == nil else { return true }

            let passthrough = textField as? ChogumiPassthroughTextField
            let currentDisplayed = textField.text ?? ""
            let expectedMasked = ChogumiMaskedTextBuffer.maskedString(for: plainText)
            if currentDisplayed != expectedMasked {
                let reconciled = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
                    previousPlainText: plainText,
                    displayedText: currentDisplayed,
                    caretUTF16Offset: passthrough?.currentUTF16Selection()?.location
                )
                plainText = reconciled.plainText
            }

            let utf16Ranges = ranges.map { value -> ChogumiMaskedTextBuffer.UTF16Range in
                let nsRange = value.rangeValue
                return ChogumiMaskedTextBuffer.UTF16Range(
                    location: nsRange.location,
                    length: nsRange.length
                )
            }
            let edit = ChogumiMaskedTextBuffer.applyMaskedEdit(
                plainText: plainText,
                ranges: utf16Ranges,
                replacement: string
            )
            pendingCompositionCommit = nil
            plainText = edit.plainText
            if parent.text != edit.plainText {
                parent.text = edit.plainText
            }
            let accepted = parent.text
            plainText = accepted
            passthrough?.maskedCharacterCount = accepted.count

            let finalDisplay = ChogumiMaskedTextBuffer.maskedString(for: accepted)
            let finalCaret = min(edit.caretUTF16Offset, accepted.count)
            performProgrammaticMutation {
                textField.text = finalDisplay
                passthrough?.restoreUTF16Selection(
                    ChogumiMaskedTextBuffer.UTF16Range(location: finalCaret, length: 0)
                )
            }
            textField.undoManager?.removeAllActions()
            return false
        }

        @objc func handleEditingChanged(_ sender: UITextField) {
            guard !isProgrammaticMutation else { return }
            guard sender.markedTextRange == nil else { return }
            pendingCompositionCommit = nil
            let passthrough = sender as? ChogumiPassthroughTextField

            if parent.configuration.masksTextVisually {
                let reconciled = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
                    previousPlainText: plainText,
                    displayedText: sender.text ?? "",
                    caretUTF16Offset: passthrough?.currentUTF16Selection()?.location
                )
                plainText = reconciled.plainText
                if parent.text != reconciled.plainText {
                    parent.text = reconciled.plainText
                }
                let accepted = parent.text
                plainText = accepted
                passthrough?.maskedCharacterCount = accepted.count

                let finalDisplay = ChogumiMaskedTextBuffer.maskedString(for: accepted)
                let finalCaret = min(reconciled.caretUTF16Offset, accepted.count)
                if sender.markedTextRange == nil, (sender.text ?? "") != finalDisplay {
                    performProgrammaticMutation {
                        sender.text = finalDisplay
                        passthrough?.restoreUTF16Selection(
                            ChogumiMaskedTextBuffer.UTF16Range(location: finalCaret, length: 0)
                        )
                    }
                }
                sender.undoManager?.removeAllActions()
                return
            }

            let current = sender.text ?? ""
            plainText = current
            if parent.text != current {
                parent.text = current
                let accepted = parent.text
                plainText = accepted
                if sender.markedTextRange == nil, (sender.text ?? "") != accepted {
                    performProgrammaticMutation {
                        sender.text = accepted
                    }
                }
            }
            passthrough?.maskedCharacterCount = plainText.count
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
            let passthrough = textField as? ChogumiPassthroughTextField
            plainText = parent.text
            passthrough?.maskedCharacterCount = plainText.count
            let expectedDisplay = ChogumiMaskedTextBuffer.displayedText(
                for: plainText,
                masksVisually: parent.configuration.masksTextVisually
            )
            if textField.markedTextRange == nil, (textField.text ?? "") != expectedDisplay {
                performProgrammaticMutation {
                    textField.text = expectedDisplay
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
