import ChogumiModel
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 统一编辑器纯状态与校验规则

/// 编辑器标题栏形态（与安卓 `ComposerTitle` 对齐）。
public enum ChogumiComposerTitleMode: Sendable, Equatable, Hashable {
    case none
    case required(placeholder: String)
    case optional(placeholder: String)

    public var isVisible: Bool {
        if case .none = self { return false }
        return true
    }

    public var isRequired: Bool {
        if case .required = self { return true }
        return false
    }

    public var placeholder: String {
        switch self {
        case .none: ""
        case .required(let placeholder), .optional(let placeholder): placeholder
        }
    }
}

/// 单排 7 钮 BBCode 工具栏的原地展开分组。
public enum ChogumiComposerToolGroup: String, CaseIterable, Sendable, Equatable, Hashable {
    case style
    case size
    case insert
    case block
}

/// 统一编辑器标题输入行在预览与发送态下的触控分流动作。
public enum ChogumiComposerPreviewTitleTapAction: Sendable, Equatable, Hashable {
    /// 正常编辑态：不挂载拦截层，直接透传给原生 `TextField`。
    case passthrough
    /// 预览态且未在发送：整行点击退出预览并聚焦标题输入框，避免禁用 `TextField` 形成死区把触控吸进上方控件。
    case exitPreviewAndFocusTitle
    /// 发送冻结态：整行吸收点击不改变状态，防止触控穿透或吸附到相邻控件。
    case absorbOnly
}

/// 统一编辑器提交门控与字数上限纯函数（全应用共用唯一校验真源）。
public enum ChogumiComposerValidation {
    /// 判定标题输入行在当前预览与提交状态下的触控拦截策略。
    public nonisolated static func previewTitleTapAction(
        isPreviewing: Bool,
        isSending: Bool
    ) -> ChogumiComposerPreviewTitleTapAction {
        if isSending {
            return .absorbOnly
        }
        if isPreviewing {
            return .exitPreviewAndFocusTitle
        }
        return .passthrough
    }
    public nonisolated static func canSubmit(
        title: String,
        titleMode: ChogumiComposerTitleMode,
        body: String,
        pollDraft: ReactionPollDraft?,
        maxBodyLength: Int?,
        isSending: Bool,
        extraRequirement: Bool = true
    ) -> Bool {
        guard !isSending, extraRequirement else { return false }
        if titleMode.isRequired, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        let hasBody = !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let pollDraft {
            guard pollDraft.isComplete else { return false }
        } else if !hasBody {
            return false
        }
        if let maxBodyLength, body.count > maxBodyLength {
            return false
        }
        return true
    }

    public nonisolated static func isOverLength(body: String, maxBodyLength: Int?) -> Bool {
        guard let maxBodyLength else { return false }
        return body.count > maxBodyLength
    }

    /// 将字符偏移安全钳制到目标字符串边界并生成 `String.Index`。
    public nonisolated static func clampedIndex(offset: Int, in text: String) -> String.Index {
        let clamped = min(max(offset, 0), text.count)
        return text.index(text.startIndex, offsetBy: clamped)
    }

    /// 从 SwiftUI `TextSelection` 提取字符偏移区间；未选中时落回上一次保存区间或文本末尾。
    public nonisolated static func characterRange(
        from selection: TextSelection?,
        in text: String,
        fallback: Range<Int>?
    ) -> Range<Int> {
        let count = text.count
        if let selection {
            switch selection.indices {
            case .selection(let range):
                if range.lowerBound >= text.startIndex,
                   range.upperBound <= text.endIndex,
                   range.lowerBound <= range.upperBound {
                    let start = text.distance(from: text.startIndex, to: range.lowerBound)
                    let end = text.distance(from: text.startIndex, to: range.upperBound)
                    return start..<end
                }
            case .multiSelection(let rangeSet):
                if let first = rangeSet.ranges.first,
                   first.lowerBound >= text.startIndex,
                   first.upperBound <= text.endIndex,
                   first.lowerBound <= first.upperBound {
                    let start = text.distance(from: text.startIndex, to: first.lowerBound)
                    let end = text.distance(from: text.startIndex, to: first.upperBound)
                    return start..<end
                }
            @unknown default:
                break
            }
        }
        if let fallback {
            let lower = min(max(fallback.lowerBound, 0), count)
            let upper = min(max(fallback.upperBound, lower), count)
            return lower..<upper
        }
        return count..<count
    }
}

/// 统一 BBCode 编辑器共享几何常数。
public enum ChogumiComposerLayoutMetrics {
    public nonisolated static let toolbarHeight: CGFloat = 44
    public nonisolated static let toolbarButtonMinWidth: CGFloat = 36
    public nonisolated static let toolbarButtonHeight: CGFloat = 34
    public nonisolated static let toolbarDividerHeight: CGFloat = 18
    public nonisolated static let minEditorHeight: CGFloat = 160
    public nonisolated static let minEditorHeightWithPoll: CGFloat = 96
}

// MARK: - 统一原生 iOS 26 BBCode 编辑器面板

/// 全应用唯一的 BBCode 发帖 / 回帖 / 编辑 / 发动态编辑器面板：
/// - 顶栏纯语义图标（`xmark` 取消 + 居中标题 + `paperplane.fill` / `checkmark` 提交）；
/// - 可选上下文眉栏（回复目标胶囊 / 目标小组选择器 / 380 字计数）；
/// - 原生 SwiftUI `TextEditor(text:selection:)` 配实时选区追踪（包裹 BBCode 标签或光标处插表情）；
/// - 单排 7 钮原地展开工具栏（表情最左 / 样式 / 字号 / 插入 / 段落 / 同高度原地预览 / 清空二次确认）；
/// - 与系统键盘等高无缝切换的 7 族 Bangumi 表情面板，以及独立模组接入的 `ChogumiReactionPollEditor`。
public struct ChogumiComposerSheet<HeaderAccessory: View>: View {
    public let navigationTitle: String
    public let titleMode: ChogumiComposerTitleMode
    @Binding public var titleText: String
    @Binding public var sourceText: String
    public let placeholder: String
    public let submitSymbolName: String
    public let submitAccessibilityLabel: String
    public let maxBodyLength: Int?
    public let pollPalette: [Int]
    public let readingTextSize: ReadingTextSize
    public let isSending: Bool
    public let canSubmitExtra: Bool
    public let failureNotices: FailureNoticeCenter?
    public let onCancel: @MainActor () -> Void
    public let onSubmit: @MainActor () -> Void
    private let headerAccessory: () -> HeaderAccessory

    private enum FocusTarget: Hashable {
        case title
        case body
    }

    @State private var bodyText = ""
    @State private var pollDraft: ReactionPollDraft?
    @State private var lastEmittedSource: String?
    @State private var textSelection: TextSelection?
    @State private var savedSelectionRange: Range<Int>?
    @State private var expandedGroup: ChogumiComposerToolGroup?
    @State private var isSmileyPickerOpen = false
    @State private var isHandingOverToKeyboard = false
    @State private var isPreviewing = false
    @State private var fullStageHeight: CGFloat = 0
    @State private var measuredKeyboardOverlap: CGFloat?

    @State private var isLinkAlertPresented = false
    @State private var linkURLInput = ""
    @State private var linkLabelInput = ""

    @State private var isImageAlertPresented = false
    @State private var imageURLInput = ""

    @State private var isClearConfirmPresented = false
    @State private var pendingFocusTask: Task<Void, Never>?

    @FocusState private var focusedField: FocusTarget?

    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        navigationTitle: String,
        titleMode: ChogumiComposerTitleMode = .none,
        titleText: Binding<String> = .constant(""),
        sourceText: Binding<String>,
        placeholder: String,
        submitSymbolName: String = "paperplane.fill",
        submitAccessibilityLabel: String = "发送",
        maxBodyLength: Int? = nil,
        pollPalette: [Int] = [],
        readingTextSize: ReadingTextSize = .standard,
        isSending: Bool,
        canSubmitExtra: Bool = true,
        failureNotices: FailureNoticeCenter? = nil,
        onCancel: @escaping @MainActor () -> Void,
        onSubmit: @escaping @MainActor () -> Void,
        @ViewBuilder headerAccessory: @escaping () -> HeaderAccessory
    ) {
        self.navigationTitle = navigationTitle
        self.titleMode = titleMode
        self._titleText = titleText
        self._sourceText = sourceText
        self.placeholder = placeholder
        self.submitSymbolName = submitSymbolName
        self.submitAccessibilityLabel = submitAccessibilityLabel
        self.maxBodyLength = maxBodyLength
        self.pollPalette = pollPalette
        self.readingTextSize = readingTextSize
        self.isSending = isSending
        self.canSubmitExtra = canSubmitExtra
        self.failureNotices = failureNotices
        self.onCancel = onCancel
        self.onSubmit = onSubmit
        self.headerAccessory = headerAccessory
    }

    private var pollMarkerURL: String {
        mediaURLResolver.devAppURL(id: ReactionPollSpec.appId)
    }

    private var supportsPoll: Bool {
        pollPalette.count >= ReactionPollSpec.minOptions && !pollMarkerURL.isEmpty
    }

    private var composedSource: String {
        guard supportsPoll else { return bodyText }
        return ReactionPollDraft.join(body: bodyText, draft: pollDraft, markerURL: pollMarkerURL)
    }

    private var canSubmit: Bool {
        ChogumiComposerValidation.canSubmit(
            title: titleText,
            titleMode: titleMode,
            body: bodyText,
            pollDraft: pollDraft,
            maxBodyLength: maxBodyLength,
            isSending: isSending,
            extraRequirement: canSubmitExtra
        )
    }

    private var isOverLength: Bool {
        ChogumiComposerValidation.isOverLength(body: bodyText, maxBodyLength: maxBodyLength)
    }

    private var canClearBody: Bool {
        !bodyText.isEmpty && !isPreviewing && !isSending
    }

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        if newHeight > 0 {
                            fullStageHeight = newHeight
                        }
                    }
                    .ignoresSafeArea(.keyboard, edges: .bottom)

                GeometryReader { stageProxy in
                    let currentHeight = stageProxy.size.height
                    let stageHeight = max(currentHeight, fullStageHeight)
                    let liveKeyboardOverlap = max(0, stageHeight - currentHeight)
                    let panelHeight = SmileyPickerLayoutMetrics.resolvedPanelHeight(
                        measuredKeyboardOverlap: measuredKeyboardOverlap,
                        stageHeight: stageHeight
                    )
                    let visibleSmileySlotHeight = SmileyPickerLayoutMetrics.visibleSlotHeight(
                        isOpen: isSmileyPickerOpen && !isPreviewing,
                        isHandingOverToKeyboard: isHandingOverToKeyboard && !isPreviewing,
                        panelHeight: panelHeight,
                        liveKeyboardOverlap: liveKeyboardOverlap
                    )

                    VStack(alignment: .leading, spacing: 0) {
                        headerAccessory()

                        if titleMode.isVisible {
                            titleFieldRow
                            Rectangle()
                                .fill(ChogumiColors.strokeSubtle)
                                .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                                .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                                .accessibilityHidden(true)
                        }

                        editorOrPreviewArea

                        if let maxBodyLength {
                            HStack {
                                Spacer(minLength: 0)
                                Text(verbatim: "\(String(bodyText.count)) / \(String(maxBodyLength))")
                                    .font(ChogumiTypography.meta.monospacedDigit())
                                    .foregroundStyle(isOverLength ? ChogumiColors.danger : ChogumiColors.inkTertiary)
                            }
                            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                            .padding(.bottom, ChogumiSpacing.xs)
                        }

                        bbCodeToolbarBar

                        ZStack(alignment: .top) {
                            ChogumiColors.elevated

                            ChogumiSmileyPicker(
                                height: panelHeight,
                                isDisabled: isSending || !isSmileyPickerOpen || isPreviewing
                            ) { code in
                                insertSmiley(code: code)
                            }
                            .opacity(isSmileyPickerOpen && !isPreviewing ? 1 : 0)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: visibleSmileySlotHeight, alignment: .top)
                        .clipped()
                        .allowsHitTesting(isSmileyPickerOpen && !isPreviewing && visibleSmileySlotHeight > 0)
                        .accessibilityHidden(!isSmileyPickerOpen || isPreviewing || visibleSmileySlotHeight <= 0)
                    }
                    .frame(width: stageProxy.size.width, height: currentHeight, alignment: .top)
                    .background(alignment: .bottom) {
                        if visibleSmileySlotHeight > 0 {
                            ChogumiColors.elevated
                                .frame(height: visibleSmileySlotHeight)
                                .ignoresSafeArea(.container, edges: .bottom)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        let stage = max(newHeight, fullStageHeight)
                        let overlap = max(0, stage - newHeight)
                        if overlap > SmileyPickerLayoutMetrics.softwareKeyboardThreshold {
                            measuredKeyboardOverlap = overlap
                            if isHandingOverToKeyboard, overlap >= panelHeight - 2 {
                                isHandingOverToKeyboard = false
                            }
                        }
                    }
                }
            }
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: navigationTitle))
            .modifier(ComposerInlineNavTitleModifier())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        syncSourceOut()
                        teardownInputSession(animated: false)
                        onCancel()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .disabled(isSending)
                    .accessibilityLabel(Text(verbatim: "取消"))
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        teardownInputSession(animated: true)
                        onSubmit()
                    } label: {
                        if isSending {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: submitSymbolName)
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSubmit)
                    .accessibilityLabel(Text(verbatim: submitAccessibilityLabel))
                }
            }
            .modifier(ComposerFailureNoticeHostModifier(center: failureNotices))
        }
        .chogumiComposerSheetPresentation()
        .interactiveDismissDisabled(isSending)
        .onAppear {
            hydrateFromSource(sourceText)
            if !isSmileyPickerOpen && !isPreviewing {
                focusedField = (titleMode.isVisible && titleText.isEmpty) ? .title : .body
            }
        }
        .onDisappear {
            cancelPendingFocusTask()
        }
        .onChange(of: sourceText) { _, next in
            if next != lastEmittedSource {
                hydrateFromSource(next)
            }
        }
        .onChange(of: bodyText) { _, _ in
            syncSourceOut()
        }
        .onChange(of: pollDraft) { _, _ in
            syncSourceOut()
        }
        .onChange(of: textSelection) { _, next in
            guard let next else { return }
            savedSelectionRange = ChogumiComposerValidation.characterRange(
                from: next,
                in: bodyText,
                fallback: savedSelectionRange
            )
        }
        .onChange(of: focusedField) { _, next in
            if next != nil {
                if isSmileyPickerOpen {
                    if measuredKeyboardOverlap != nil {
                        isHandingOverToKeyboard = true
                        isSmileyPickerOpen = false
                    } else {
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                            isSmileyPickerOpen = false
                        }
                    }
                }
            } else if isHandingOverToKeyboard {
                isHandingOverToKeyboard = false
            }
        }
        .onChange(of: isSending) { _, sending in
            if sending {
                cancelPendingFocusTask()
                focusedField = nil
                isHandingOverToKeyboard = false
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                    expandedGroup = nil
                    isSmileyPickerOpen = false
                }
            }
        }
        #if canImport(UIKit)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            isHandingOverToKeyboard = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isHandingOverToKeyboard = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            if focusedField != nil,
               let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
               frame.height <= SmileyPickerLayoutMetrics.softwareKeyboardThreshold {
                measuredKeyboardOverlap = nil
                isHandingOverToKeyboard = false
            }
        }
        #endif
        .alert("插入链接", isPresented: $isLinkAlertPresented) {
            TextField("链接地址（https://...）", text: $linkURLInput)
            TextField("链接文字（选填）", text: $linkLabelInput)
            Button("取消", role: .cancel) {}
            Button("插入") {
                applyLinkInsert()
            }
            .disabled(linkURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("插入图片", isPresented: $isImageAlertPresented) {
            TextField("图片地址（https://...）", text: $imageURLInput)
            Button("取消", role: .cancel) {}
            Button("插入") {
                applyImageInsert()
            }
            .disabled(imageURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: - 标题输入行

    private var titleFieldRow: some View {
        let tapAction = ChogumiComposerValidation.previewTitleTapAction(
            isPreviewing: isPreviewing,
            isSending: isSending
        )
        let trimmedTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        let previewAccessibilityLabel = trimmedTitle.isEmpty
            ? titleMode.placeholder
            : "\(titleMode.placeholder)：\(trimmedTitle)"

        return TextField(
            "",
            text: $titleText,
            prompt: Text(verbatim: titleMode.placeholder)
                .foregroundStyle(ChogumiColors.inkTertiary)
        )
        .font(ChogumiTypography.sectionTitle)
        .foregroundStyle(ChogumiColors.inkPrimary)
        .disabled(isSending || isPreviewing)
        .focused($focusedField, equals: .title)
        .allowsHitTesting(tapAction == .passthrough)
        .accessibilityHidden(tapAction == .exitPreviewAndFocusTitle)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
        .padding(.vertical, ChogumiSpacing.sm)
        .contentShape(.rect)
        .overlay {
            if tapAction != .passthrough {
                Button {
                    if tapAction == .exitPreviewAndFocusTitle {
                        exitPreview(focus: .title)
                    }
                } label: {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: previewAccessibilityLabel))
                .accessibilityHint(
                    tapAction == .exitPreviewAndFocusTitle
                        ? Text(verbatim: "轻点退出预览并编辑标题")
                        : Text(verbatim: "")
                )
                .accessibilityHidden(tapAction == .absorbOnly)
            }
        }
    }

    // MARK: - 编辑区与原地等高预览区

    private var editorOrPreviewArea: some View {
        ZStack {
            if isPreviewing {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Image(systemName: "eye")
                                .font(ChogumiTypography.badge.weight(.semibold))
                                .accessibilityHidden(true)
                            Text(verbatim: "实时排版预览（轻点空白处回到编辑）")
                                .font(ChogumiTypography.badge.weight(.medium))
                        }
                        .foregroundStyle(ChogumiColors.accent)
                        .padding(.horizontal, ChogumiSpacing.xs)
                        .padding(.vertical, ChogumiSpacing.xxs)
                        .background(ChogumiColors.accentSoft, in: .capsule)

                        if titleMode.isVisible, !titleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(verbatim: titleText)
                                .font(ChogumiTypography.pageTitle)
                                .lineSpacing(ChogumiReadingMetrics.articleTitleLineSpacing)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if composedSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(verbatim: "暂无可预览内容")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .padding(.top, ChogumiSpacing.xs)
                        } else {
                            let previewPlugin: AnyBBCodeBlockPlugin? = supportsPoll
                                ? AnyBBCodeBlockPlugin(
                                    ReactionPollBBCodePlugin(
                                        palette: pollPalette,
                                        reactions: [],
                                        markerURL: pollMarkerURL,
                                        isDisabled: true
                                    )
                                )
                                : nil
                            BBCodeView(
                                source: composedSource,
                                contentKey: "composer-preview",
                                textSize: readingTextSize,
                                readingRole: titleMode.isVisible ? .article : .comment,
                                blockPlugin: previewPlugin
                            )
                        }

                        Spacer(minLength: ChogumiSpacing.xl)
                    }
                    .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                    .padding(.vertical, ChogumiSpacing.sm)
                    .frame(maxWidth: .infinity, minHeight: ChogumiComposerLayoutMetrics.minEditorHeight, alignment: .topLeading)
                    .contentShape(.rect)
                    .onTapGesture {
                        exitPreview()
                    }
                }
                .transition(.opacity)
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                            ZStack(alignment: .topLeading) {
                                if bodyText.isEmpty {
                                    Text(verbatim: placeholder)
                                        .font(ChogumiTypography.bodyReading)
                                        .lineSpacing(ChogumiReadingMetrics.lineSpacing(for: readingTextSize, role: .comment))
                                        .foregroundStyle(ChogumiColors.inkTertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 5)
                                        .allowsHitTesting(false)
                                }

                                TextEditor(text: $bodyText, selection: $textSelection)
                                    .font(ChogumiTypography.bodyReading)
                                    .lineSpacing(ChogumiReadingMetrics.lineSpacing(for: readingTextSize, role: .comment))
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                    .scrollContentBackground(.hidden)
                                    .scrollDisabled(true)
                                    .focused($focusedField, equals: .body)
                                    .disabled(isSending)
                                    .frame(
                                        minHeight: pollDraft == nil
                                            ? ChogumiComposerLayoutMetrics.minEditorHeight
                                            : ChogumiComposerLayoutMetrics.minEditorHeightWithPoll
                                    )
                            }

                            if pollDraft != nil {
                                ChogumiReactionPollEditor(
                                    draft: Binding(
                                        get: {
                                            pollDraft ?? ReactionPollDraft(question: "", options: [])
                                        },
                                        set: { updated in
                                            pollDraft = updated
                                        }
                                    ),
                                    palette: pollPalette,
                                    isEnabled: !isSending,
                                    onRemovePoll: {
                                        pollDraft = nil
                                    }
                                )
                                .id("composer_poll_editor")
                            }
                        }
                        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin - 4)
                        .padding(.vertical, ChogumiSpacing.xs)
                    }
                    .onChange(of: pollDraft != nil) { _, hasPoll in
                        guard hasPoll else { return }
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                            isSmileyPickerOpen = false
                        }
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion)) {
                            scrollProxy.scrollTo("composer_poll_editor", anchor: .bottom)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 单排 7 钮原地展开 BBCode 工具栏

    private var bbCodeToolbarBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                .accessibilityHidden(true)

            HStack(spacing: ChogumiSpacing.xxs) {
                if let group = expandedGroup {
                    expandedGroupTools(group)
                } else {
                    collapsedMainTools
                }
            }
            .padding(.horizontal, ChogumiSpacing.xs)
            .frame(height: ChogumiComposerLayoutMetrics.toolbarHeight)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.xs)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                value: expandedGroup
            )
        }
    }

    @ViewBuilder
    private var collapsedMainTools: some View {
        let editingDisabled = isPreviewing || isSending

        toolbarIconButton(
            systemImage: isSmileyPickerOpen ? "keyboard" : "face.smiling",
            label: isSmileyPickerOpen ? "切换回键盘" : "插入表情",
            isActive: isSmileyPickerOpen,
            isDisabled: editingDisabled
        ) {
            toggleSmileyPicker()
        }

        toolbarIconButton(
            systemImage: "bold",
            label: "文字样式",
            isActive: false,
            isDisabled: editingDisabled
        ) {
            expandedGroup = .style
        }

        toolbarIconButton(
            systemImage: "textformat.size",
            label: "文字大小",
            isActive: false,
            isDisabled: editingDisabled
        ) {
            expandedGroup = .size
        }

        toolbarIconButton(
            systemImage: "plus.circle",
            label: "插入图片、链接或投票",
            isActive: pollDraft != nil,
            isDisabled: editingDisabled
        ) {
            expandedGroup = .insert
        }

        toolbarIconButton(
            systemImage: "text.quote",
            label: "引用、遮罩与代码",
            isActive: false,
            isDisabled: editingDisabled
        ) {
            expandedGroup = .block
        }

        toolbarVerticalDivider

        toolbarIconButton(
            systemImage: isPreviewing ? "eye.fill" : "eye",
            label: isPreviewing ? "退出预览" : "实时预览",
            isActive: isPreviewing,
            isDisabled: isSending
        ) {
            togglePreview()
        }

        toolbarIconButton(
            systemImage: "trash",
            label: "清空正文",
            isActive: false,
            isDisabled: !canClearBody
        ) {
            isClearConfirmPresented = true
        }
        .confirmationDialog(
            "清空当前正文？",
            isPresented: $isClearConfirmPresented,
            titleVisibility: .visible
        ) {
            Button("清空", role: .destructive) {
                clearBodyText()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: "将清空正文输入框中的全部内容。")
        }
    }

    @ViewBuilder
    private func expandedGroupTools(_ group: ChogumiComposerToolGroup) -> some View {
        toolbarIconButton(
            systemImage: "chevron.left",
            label: "收起工具组",
            isActive: false,
            isDisabled: isSending
        ) {
            expandedGroup = nil
        }

        toolbarVerticalDivider

        switch group {
        case .style:
            toolbarIconButton(systemImage: "bold", label: "粗体", isActive: false, isDisabled: isSending) {
                applyTag(.bold)
            }
            toolbarIconButton(systemImage: "italic", label: "斜体", isActive: false, isDisabled: isSending) {
                applyTag(.italic)
            }
            toolbarIconButton(systemImage: "underline", label: "下划线", isActive: false, isDisabled: isSending) {
                applyTag(.underline)
            }
            toolbarIconButton(systemImage: "strikethrough", label: "删除线", isActive: false, isDisabled: isSending) {
                applyTag(.strike)
            }

        case .size:
            toolbarLabeledButton(systemImage: "textformat.size.larger", title: "大", isActive: false, isDisabled: isSending) {
                applyTag(.sizeLarge)
            }
            toolbarLabeledButton(systemImage: "textformat.size", title: "中", isActive: false, isDisabled: isSending) {
                applyTag(.sizeMedium)
            }
            toolbarLabeledButton(systemImage: "textformat.size.smaller", title: "小", isActive: false, isDisabled: isSending) {
                applyTag(.sizeSmall)
            }

        case .insert:
            toolbarLabeledButton(systemImage: "photo", title: "图片", isActive: false, isDisabled: isSending) {
                imageURLInput = ""
                isImageAlertPresented = true
            }
            toolbarLabeledButton(systemImage: "link", title: "链接", isActive: false, isDisabled: isSending) {
                let edit = currentTextEdit()
                linkURLInput = ""
                linkLabelInput = edit.selected
                isLinkAlertPresented = true
            }
            if supportsPoll {
                toolbarLabeledButton(
                    systemImage: pollDraft != nil ? "chart.bar.fill" : "chart.bar",
                    title: "投票",
                    isActive: pollDraft != nil,
                    isDisabled: isSending
                ) {
                    if pollDraft != nil {
                        pollDraft = nil
                    } else {
                        pollDraft = ReactionPollDraft.makeNew(palette: pollPalette)
                    }
                    expandedGroup = nil
                }
            }

        case .block:
            toolbarLabeledButton(systemImage: "text.quote", title: "引用", isActive: false, isDisabled: isSending) {
                applyTag(.quote)
            }
            toolbarLabeledButton(systemImage: "eye.slash", title: "遮罩", isActive: false, isDisabled: isSending) {
                applyTag(.mask)
            }
            toolbarLabeledButton(
                systemImage: "chevron.left.forwardslash.chevron.right",
                title: "代码",
                isActive: false,
                isDisabled: isSending
            ) {
                applyTag(.code)
            }
        }
    }

    private var toolbarVerticalDivider: some View {
        Rectangle()
            .fill(ChogumiColors.strokeSubtle)
            .frame(width: ChogumiControlMetrics.strokeHairlineWidth, height: ChogumiComposerLayoutMetrics.toolbarDividerHeight)
            .accessibilityHidden(true)
    }

    private func toolbarIconButton(
        systemImage: String,
        label: String,
        isActive: Bool,
        isDisabled: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(ChogumiTypography.body.weight(.semibold))
                .foregroundStyle(isActive ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                .frame(maxWidth: .infinity)
                .frame(
                    minWidth: ChogumiComposerLayoutMetrics.toolbarButtonMinWidth,
                    minHeight: ChogumiComposerLayoutMetrics.toolbarButtonHeight
                )
                .background(isActive ? ChogumiColors.accentSoft : Color.clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? ChogumiControlMetrics.disabledButtonOpacity : 1.0)
        .accessibilityLabel(Text(verbatim: label))
    }

    private func toolbarLabeledButton(
        systemImage: String,
        title: String,
        isActive: Bool,
        isDisabled: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: systemImage)
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? ChogumiColors.accent : ChogumiColors.inkPrimary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: ChogumiComposerLayoutMetrics.toolbarButtonHeight)
            .background(isActive ? ChogumiColors.accentSoft : Color.clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? ChogumiControlMetrics.disabledButtonOpacity : 1.0)
    }

    // MARK: - 文本选区编辑、表情插入、预览与草稿同步

    private func hydrateFromSource(_ source: String) {
        if supportsPoll {
            let split = ReactionPollDraft.split(
                source: source,
                palette: pollPalette,
                markerURL: pollMarkerURL
            )
            bodyText = split.body
            pollDraft = split.poll
        } else {
            bodyText = source
            pollDraft = nil
        }
        lastEmittedSource = source
        savedSelectionRange = bodyText.count..<bodyText.count
    }

    private func syncSourceOut() {
        let next = composedSource
        lastEmittedSource = next
        if sourceText != next {
            sourceText = next
        }
    }

    private func currentTextEdit() -> BBCodeTextEdit {
        let range = ChogumiComposerValidation.characterRange(
            from: textSelection,
            in: bodyText,
            fallback: savedSelectionRange
        )
        return BBCodeTextEdit(
            text: bodyText,
            selectionStart: range.lowerBound,
            selectionEnd: range.upperBound
        )
    }

    private func commitTextEdit(_ result: BBCodeTextEdit) {
        bodyText = result.text
        let caret = min(max(result.selectionStart, 0), result.text.count)
        savedSelectionRange = caret..<caret
        let index = ChogumiComposerValidation.clampedIndex(offset: caret, in: result.text)
        textSelection = TextSelection(insertionPoint: index)
    }

    private func applyTag(_ tag: BBCodeTag) {
        let updated = currentTextEdit().wrap(with: tag)
        commitTextEdit(updated)
        expandedGroup = nil
        if !isSmileyPickerOpen {
            focusedField = .body
        }
    }

    private func insertSmiley(code: String) {
        let updated = currentTextEdit().insert(smileyTextOf(code))
        commitTextEdit(updated)
    }

    private func applyLinkInsert() {
        let trimmedURL = linkURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let updated = currentTextEdit().link(url: trimmedURL, label: linkLabelInput)
        commitTextEdit(updated)
        expandedGroup = nil
        if !isSmileyPickerOpen {
            focusedField = .body
        }
    }

    private func applyImageInsert() {
        let trimmedURL = imageURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let updated = currentTextEdit().image(url: trimmedURL)
        commitTextEdit(updated)
        expandedGroup = nil
        if !isSmileyPickerOpen {
            focusedField = .body
        }
    }

    private func clearBodyText() {
        bodyText = ""
        savedSelectionRange = 0..<0
        textSelection = TextSelection(insertionPoint: bodyText.startIndex)
    }

    private func toggleSmileyPicker() {
        cancelPendingFocusTask()
        let animation = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
        if isSmileyPickerOpen {
            expandedGroup = nil
            if measuredKeyboardOverlap != nil {
                isHandingOverToKeyboard = true
                isSmileyPickerOpen = false
            } else {
                withAnimation(animation) {
                    isSmileyPickerOpen = false
                }
            }
            focusedField = .body
        } else {
            isHandingOverToKeyboard = false
            focusedField = nil
            if measuredKeyboardOverlap != nil {
                expandedGroup = nil
                withAnimation(animation) {
                    isSmileyPickerOpen = true
                }
            } else {
                withAnimation(animation) {
                    expandedGroup = nil
                    isSmileyPickerOpen = true
                }
            }
        }
    }

    private func togglePreview() {
        if isPreviewing {
            exitPreview()
        } else {
            cancelPendingFocusTask()
            focusedField = nil
            isHandingOverToKeyboard = false
            withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                expandedGroup = nil
                isSmileyPickerOpen = false
                isPreviewing = true
            }
        }
    }

    private func exitPreview(focus: FocusTarget = .body) {
        guard !isSending else { return }
        cancelPendingFocusTask()
        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
            expandedGroup = nil
            isPreviewing = false
        }
        if focus == .title {
            pendingFocusTask = Task { @MainActor in
                await Task.yield()
                guard !Task.isCancelled else { return }
                pendingFocusTask = nil
                guard !isPreviewing, !isSending, !isSmileyPickerOpen else { return }
                focusedField = .title
            }
        } else {
            focusedField = focus
        }
    }

    private func cancelPendingFocusTask() {
        pendingFocusTask?.cancel()
        pendingFocusTask = nil
    }

    private func teardownInputSession(animated: Bool) {
        cancelPendingFocusTask()
        focusedField = nil
        isHandingOverToKeyboard = false
        if animated {
            withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                isSmileyPickerOpen = false
            }
        } else {
            isSmileyPickerOpen = false
        }
    }
}

public extension ChogumiComposerSheet where HeaderAccessory == EmptyView {
    init(
        navigationTitle: String,
        titleMode: ChogumiComposerTitleMode = .none,
        titleText: Binding<String> = .constant(""),
        sourceText: Binding<String>,
        placeholder: String,
        submitSymbolName: String = "paperplane.fill",
        submitAccessibilityLabel: String = "发送",
        maxBodyLength: Int? = nil,
        pollPalette: [Int] = [],
        readingTextSize: ReadingTextSize = .standard,
        isSending: Bool,
        canSubmitExtra: Bool = true,
        failureNotices: FailureNoticeCenter? = nil,
        onCancel: @escaping @MainActor () -> Void,
        onSubmit: @escaping @MainActor () -> Void
    ) {
        self.init(
            navigationTitle: navigationTitle,
            titleMode: titleMode,
            titleText: titleText,
            sourceText: sourceText,
            placeholder: placeholder,
            submitSymbolName: submitSymbolName,
            submitAccessibilityLabel: submitAccessibilityLabel,
            maxBodyLength: maxBodyLength,
            pollPalette: pollPalette,
            readingTextSize: readingTextSize,
            isSending: isSending,
            canSubmitExtra: canSubmitExtra,
            failureNotices: failureNotices,
            onCancel: onCancel,
            onSubmit: onSubmit,
            headerAccessory: { EmptyView() }
        )
    }
}

public extension View {
    /// 统一 BBCode 撰写与回复弹层容器配置：恒定使用 `.large` 档位承载正文、工具栏与系统键盘/表情面板切换，避免收起键盘切表情或预览时掉入 `.medium` 半屏把编辑框挤没。
    func chogumiComposerSheetPresentation() -> some View {
        #if os(iOS)
        self
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        #else
        self
        #endif
    }
}

private struct ComposerInlineNavTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.navigationBarTitleDisplayMode(.inline)
        #else
        content
        #endif
    }
}

private struct ComposerFailureNoticeHostModifier: ViewModifier {
    let center: FailureNoticeCenter?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let center {
            content.failureNoticeHost(center)
        } else {
            content
        }
    }
}
