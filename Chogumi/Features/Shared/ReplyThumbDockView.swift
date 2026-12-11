import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 共享折叠式底部液态玻璃回复拇指坞与独立弹窗宿主

/// 跨话题（`.topic`）、日志长评（`.blog`）、目录留言（`.index`）、单集讨论（`.episode`）与动态详情复用的唯一底部回复入口：
/// - **常态严格收拢**：底部仅呈现右下角单枚 `48×48pt` 圆形液态玻璃撰写按钮（仅订阅 `composer.hasUnsentDraft` 布尔态显示强调色微点），零正文遮挡、按键零重绘父页面；
/// - **视觉坞与弹窗宿主严格分离**：`ChogumiReplyThumbDock` 挂载于滚动容器 `.safeAreaInset(edge: .bottom, spacing: 0)`，实际模态弹窗与 Turnstile 经 `.chogumiReplyComposerSheet(...)` 挂载于滚动容器外侧并通过同一 `zoomNamespace` 保持原生液态玻璃锚定缩放过渡，避免弹窗开关与键盘安全区回弹干扰底层滚动位置；
/// - **引用穿梭回位**：存在 `jumpReturnTitle` 时在上方居中浮出「返回刚才楼层」穿梭胶囊。
struct ChogumiReplyThumbDock: View {
    static let orbSourceID = ChogumiTransitionSourceID.sheetTrigger(surface: "replyDock", id: "orb")

    let composer: ReaderReplyComposerStore
    let jumpReturnTitle: String?
    let zoomNamespace: Namespace.ID
    let container: AppContainer
    var onOpenComposer: (@MainActor () -> Void)? = nil
    var onJumpReturn: (@MainActor () -> Void)? = nil

    var body: some View {
        GlassEffectContainer(spacing: ChogumiSpacing.xs) {
            VStack(alignment: .trailing, spacing: ChogumiSpacing.xs) {
                if let jumpReturnTitle, let onJumpReturn {
                    HStack {
                        Spacer(minLength: 0)
                        Button(action: onJumpReturn) {
                            HStack(spacing: ChogumiSpacing.xxs) {
                                Image(systemName: "arrow.uturn.left")
                                    .font(ChogumiTypography.badge.weight(.semibold))
                                    .accessibilityHidden(true)
                                Text(verbatim: jumpReturnTitle)
                                    .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                                    .lineLimit(1)
                            }
                            .foregroundStyle(ChogumiColors.onAccent)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                            .glassEffect(.regular.tint(ChogumiColors.accent).interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                    }
                    .transition(.opacity)
                }

                collapsedThumbButtonRow
            }
        }
        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
        .padding(.top, ChogumiSpacing.xs)
        .padding(.bottom, ChogumiSpacing.xs)
    }

    // MARK: - 常态：仅右侧单枚圆形液态玻璃回复钮

    private var collapsedThumbButtonRow: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            Button {
                container.makeLoginGate().run {
                    onOpenComposer?()
                    composer.isExpanded = true
                }
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(ChogumiTypography.bodyReading.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .frame(
                        width: ReaderLayoutMetrics.replyThumbButtonSide,
                        height: ReaderLayoutMetrics.replyThumbButtonSide
                    )
                    .glassEffect(.regular.interactive(), in: .circle)
                    .chogumiZoomSource(
                        id: Self.orbSourceID,
                        in: zoomNamespace,
                        cornerRadius: ReaderLayoutMetrics.replyThumbButtonSide / 2
                    )
                    .overlay(alignment: .topTrailing) {
                        if composer.hasUnsentDraft {
                            Circle()
                                .fill(ChogumiColors.accent)
                                .frame(width: ChogumiSpacing.xs, height: ChogumiSpacing.xs)
                                .offset(x: -ChogumiSpacing.xxs, y: ChogumiSpacing.xxs)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "撰写回复"))
        }
    }
}

// MARK: - 滚动容器外侧的独立回复编辑器弹窗宿主

private struct ChogumiReplyComposerSheetModifier: ViewModifier {
    let composer: ReaderReplyComposerStore
    let placeholder: String
    let navigationTitle: String
    let pollPalette: [Int]
    let zoomNamespace: Namespace.ID
    let container: AppContainer
    let onDraftTextChanged: @MainActor (String) -> Void
    let onClearReplyTarget: @MainActor () -> Void
    let onSubmit: @MainActor () -> Void
    @Binding var isTurnstilePresented: Bool
    let onTurnstileVerified: @MainActor (String) -> Void
    let onTurnstileCancel: @MainActor () -> Void

    private var isExpandedBinding: Binding<Bool> {
        Binding(
            get: { composer.isExpanded },
            set: { composer.isExpanded = $0 }
        )
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: isExpandedBinding) {
                ReplyDockComposerSheetContent(
                    composer: composer,
                    placeholder: placeholder,
                    navigationTitle: navigationTitle,
                    pollPalette: pollPalette,
                    container: container,
                    onDraftTextChanged: onDraftTextChanged,
                    onClearReplyTarget: onClearReplyTarget,
                    onSubmit: onSubmit,
                    isTurnstilePresented: $isTurnstilePresented,
                    onTurnstileVerified: onTurnstileVerified,
                    onTurnstileCancel: onTurnstileCancel
                )
                .chogumiAnchoredSheetTransition(
                    sourceID: ChogumiReplyThumbDock.orbSourceID,
                    in: zoomNamespace
                )
            }
            .onChange(of: composer.isExpanded) { _, expanded in
                if !expanded, isTurnstilePresented {
                    onTurnstileCancel()
                }
            }
    }
}

private struct ReplyDockComposerSheetContent: View {
    let composer: ReaderReplyComposerStore
    let placeholder: String
    let navigationTitle: String
    let pollPalette: [Int]
    let container: AppContainer
    let onDraftTextChanged: @MainActor (String) -> Void
    let onClearReplyTarget: @MainActor () -> Void
    let onSubmit: @MainActor () -> Void
    @Binding var isTurnstilePresented: Bool
    let onTurnstileVerified: @MainActor (String) -> Void
    let onTurnstileCancel: @MainActor () -> Void

    private var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

    private var sourceTextBinding: Binding<String> {
        Binding(
            get: { composer.text },
            set: { onDraftTextChanged($0) }
        )
    }

    var body: some View {
        let isSending = composer.isSending
        let replyTarget = composer.replyTarget

        ChogumiComposerSheet(
            navigationTitle: navigationTitle,
            sourceText: sourceTextBinding,
            placeholder: placeholder,
            pollPalette: pollPalette,
            readingTextSize: readingTextSize,
            isSending: isSending,
            failureNotices: container.failureNotices,
            onCancel: {
                composer.isExpanded = false
            },
            onSubmit: {
                onSubmit()
            }
        ) {
            if let target = replyTarget {
                HStack(spacing: ChogumiSpacing.xs) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: "arrowshape.turn.up.left")
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.accent)
                            .accessibilityHidden(true)

                        Text(verbatim: target.bannerText)
                            .font(ChogumiTypography.meta.weight(.medium).monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)

                        Button(action: onClearReplyTarget) {
                            Image(systemName: "xmark")
                                .font(ChogumiTypography.badge.weight(.semibold))
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .frame(
                                    width: ReaderLayoutMetrics.replyTargetDismissSide,
                                    height: ReaderLayoutMetrics.replyTargetDismissSide
                                )
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSending)
                        .accessibilityLabel(Text(verbatim: "取消指定楼层回复"))
                    }
                    .padding(.leading, ChogumiSpacing.sm)
                    .padding(.trailing, ChogumiSpacing.xxs)
                    .background(ChogumiColors.surface, in: .capsule)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                .padding(.top, ChogumiSpacing.xxs)
                .padding(.bottom, ChogumiSpacing.xs)
            }
        }
        .chogumiComposerSheetPresentation()
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
        .sheet(isPresented: $isTurnstilePresented) {
            TurnstileChallengeSheet(
                container: container,
                onVerified: onTurnstileVerified,
                onCancel: onTurnstileCancel
            )
        }
    }
}

extension View {
    func chogumiReplyComposerSheet(
        composer: ReaderReplyComposerStore,
        placeholder: String,
        navigationTitle: String = "回复讨论",
        pollPalette: [Int] = [],
        zoomNamespace: Namespace.ID,
        container: AppContainer,
        onDraftTextChanged: @escaping @MainActor (String) -> Void,
        onClearReplyTarget: @escaping @MainActor () -> Void,
        onSubmit: @escaping @MainActor () -> Void,
        isTurnstilePresented: Binding<Bool>,
        onTurnstileVerified: @escaping @MainActor (String) -> Void,
        onTurnstileCancel: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(
            ChogumiReplyComposerSheetModifier(
                composer: composer,
                placeholder: placeholder,
                navigationTitle: navigationTitle,
                pollPalette: pollPalette,
                zoomNamespace: zoomNamespace,
                container: container,
                onDraftTextChanged: onDraftTextChanged,
                onClearReplyTarget: onClearReplyTarget,
                onSubmit: onSubmit,
                isTurnstilePresented: isTurnstilePresented,
                onTurnstileVerified: onTurnstileVerified,
                onTurnstileCancel: onTurnstileCancel
            )
        )
    }
}

#if DEBUG
#Preview("Reply Thumb Dock Collapsed") {
    @Previewable @State var composer = ReaderReplyComposerStore()
    @Previewable @State var turnstile = false
    @Previewable @Namespace var previewNamespace
    let container = AppContainer()

    ZStack(alignment: .bottom) {
        ChogumiColors.canvas.ignoresSafeArea()
        ChogumiReplyThumbDock(
            composer: composer,
            jumpReturnTitle: "返回 #14",
            zoomNamespace: previewNamespace,
            container: container,
            onJumpReturn: {}
        )
    }
    .chogumiReplyComposerSheet(
        composer: composer,
        placeholder: "参与讨论…",
        pollPalette: commonReactions,
        zoomNamespace: previewNamespace,
        container: container,
        onDraftTextChanged: { composer.text = $0 },
        onClearReplyTarget: { composer.replyTarget = nil },
        onSubmit: {},
        isTurnstilePresented: $turnstile,
        onTurnstileVerified: { _ in },
        onTurnstileCancel: {}
    )
}
#endif
