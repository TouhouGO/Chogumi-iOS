import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 共享折叠式底部液态玻璃回复拇指坞（常态仅显示右下角单枚回复钮，点按拉起统一 BBCode 编辑器）

/// 跨话题（`.topic`）、日志长评（`.blog`）、目录留言（`.index`）、单集讨论（`.episode`）与动态详情复用的唯一底部回复入口：
/// - **常态严格收拢**：底部仅呈现右下角单枚 `48×48pt` 圆形液态玻璃撰写按钮（有未发草稿时右上叠加强调色微点），零正文遮挡；
/// - **点按或回复楼层拉起统一编辑器**：经 `LoginGate` 门控并弹出全应用唯一的 `ChogumiComposerSheet`（支持 7 钮 BBCode 工具栏、7 族 Bangumi 表情、独立模组贴贴投票、原地预览与清空二次确认）；
/// - **引用穿梭回位**：存在 `jumpReturnTitle` 时在上方居中浮出「返回刚才楼层」穿梭胶囊；
/// - 配合根滚动视图 `.safeAreaInset(edge: .bottom, spacing: 0)` 与 `.scrollEdgeEffectHidden(true, for: .bottom)`，无全宽底部模糊遮罩。
struct ChogumiReplyThumbDock: View {
    @Binding var isExpanded: Bool
    @Binding var text: String
    let replyTarget: ReaderReplyTarget?
    let placeholder: String
    var navigationTitle: String = "回复讨论"
    var pollPalette: [Int] = []
    let isSending: Bool
    let jumpReturnTitle: String?
    let container: AppContainer
    let onClearReplyTarget: @MainActor () -> Void
    let onSubmit: @MainActor () -> Void
    var onJumpReturn: (@MainActor () -> Void)? = nil
    @Binding var isTurnstilePresented: Bool
    let onTurnstileVerified: @MainActor (String) -> Void
    let onTurnstileCancel: @MainActor () -> Void

    @Namespace private var glassNamespace

    private var orbSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "replyDock", id: "orb")
    }

    private var hasUnsentDraft: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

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
        .onChange(of: replyTarget) { _, target in
            if target != nil, !isExpanded {
                isExpanded = true
            }
        }
        .sheet(isPresented: $isExpanded) {
            ChogumiComposerSheet(
                navigationTitle: navigationTitle,
                sourceText: $text,
                placeholder: placeholder,
                pollPalette: pollPalette,
                readingTextSize: readingTextSize,
                isSending: isSending,
                failureNotices: container.failureNotices,
                onCancel: {
                    isExpanded = false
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
            .chogumiAnchoredSheetTransition(
                sourceID: orbSourceID,
                in: glassNamespace
            )
        }
        .onChange(of: isExpanded) { _, expanded in
            if !expanded, isTurnstilePresented {
                onTurnstileCancel()
            }
        }
    }

    // MARK: - 常态：仅右侧单枚圆形液态玻璃回复钮

    private var collapsedThumbButtonRow: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            Button {
                container.makeLoginGate().run {
                    isExpanded = true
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
                        id: orbSourceID,
                        in: glassNamespace,
                        cornerRadius: ReaderLayoutMetrics.replyThumbButtonSide / 2
                    )
                    .overlay(alignment: .topTrailing) {
                        if hasUnsentDraft {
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

#if DEBUG
#Preview("Reply Thumb Dock Collapsed") {
    @Previewable @State var expanded = false
    @Previewable @State var text = ""
    @Previewable @State var turnstile = false
    let container = AppContainer()

    ZStack(alignment: .bottom) {
        ChogumiColors.canvas.ignoresSafeArea()
        ChogumiReplyThumbDock(
            isExpanded: $expanded,
            text: $text,
            replyTarget: nil,
            placeholder: "参与讨论…",
            pollPalette: commonReactions,
            isSending: false,
            jumpReturnTitle: "返回 #14",
            container: container,
            onClearReplyTarget: {},
            onSubmit: {},
            onJumpReturn: {},
            isTurnstilePresented: $turnstile,
            onTurnstileVerified: { _ in },
            onTurnstileCancel: {}
        )
    }
}
#endif
