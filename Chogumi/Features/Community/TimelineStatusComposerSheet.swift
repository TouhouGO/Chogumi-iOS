import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 发动态面板（380 字限制 + 本机草稿自动暂存 + Turnstile 可见验证）

struct TimelineStatusComposerSheet: View {
    @Bindable var model: TimelineViewModel
    let container: AppContainer

    private var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

    var body: some View {
        ChogumiComposerSheet(
            navigationTitle: "发动态",
            sourceText: Binding(
                get: { model.statusComposerText },
                set: { next in
                    model.statusComposerText = next
                    model.handleStatusComposerTextChanged(next)
                }
            ),
            placeholder: "写下此刻的想法…支持 BBCode 与表情",
            submitAccessibilityLabel: "发布动态",
            maxBodyLength: timelineTextLimit,
            readingTextSize: readingTextSize,
            isSending: model.isPublishingStatus,
            failureNotices: container.failureNotices,
            onCancel: {
                model.dismissStatusComposer()
            },
            onSubmit: {
                model.requestSubmitStatus()
            }
        )
        .sheet(isPresented: $model.isStatusTurnstilePresented) {
            TurnstileChallengeSheet(
                container: container,
                onVerified: { token in
                    model.completeStatusTurnstile(token: token)
                },
                onCancel: {
                    model.cancelStatusTurnstile()
                }
            )
        }
        .chogumiComposerSheetPresentation()
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }
}
