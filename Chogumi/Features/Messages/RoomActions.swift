import ChogumiModel
import ChogumiUI
import SwiftUI

struct RoomActions<Preview: View>: View {
    let message: DollarsMessage
    let model: DollarsViewModel
    let dismiss: () -> Void
    let authorize: () -> Void
    let reply: (DollarsMessage) -> Void
    let mention: (DollarsMessage) -> Void
    @ViewBuilder let preview: () -> Preview
    @Environment(\.chogumiLoginGate) private var loginGate

    private var side: HorizontalAlignment { message.mine ? .trailing : .leading }

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial).ignoresSafeArea()
            ScrollView {
                GlassEffectContainer(spacing: ChogumiSpacing.sm) {
                    VStack(alignment: side, spacing: ChogumiSpacing.sm) {
                        if let id = message.roomID, model.connected, model.authorized {
                            reactions(id)
                        }
                        preview().allowsHitTesting(false).accessibilityHidden(true)
                        menu
                    }
                    .padding(ChogumiSpacing.md)
                    .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .simultaneousGesture(TapGesture().onEnded { dismiss() })
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
    }

    private func reactions(_ id: Int64) -> some View {
        HStack(spacing: 0) {
            ForEach(["❤️", "👍", "😂", "✨", "👀", "😮"], id: \.self) { emoji in
                Button {
                    dismiss()
                    loginGate.run { model.react(id, emoji: emoji) }
                } label: {
                    Text(verbatim: emoji).font(ChogumiTypography.pageTitle)
                        .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                        .background(message.reactions[model.viewer] == emoji ? ChogumiColors.accent.opacity(0.2) : .clear, in: .circle)
                }
            }
        }
        .padding(ChogumiSpacing.xxs)
        .glassEffect()
    }

    private var menu: some View {
        let saved = model.notes.saved.contains(message.id)
        return VStack(spacing: 0) {
            if message.roomID != nil, model.connected {
                action("回复", "arrowshape.turn.up.left") { reply(message) }
                if !model.authorized { action("授权后回应消息", "face.smiling", authorize) }
            }
            if !message.mine && message.uid > 0 {
                action("提及", "at") { mention(message) }
            }
            action(saved ? "取消收藏" : "收藏", "bookmark") {
                if saved { model.notes.saved.remove(message.id) }
                else { model.notes.saved.insert(message.id) }
            }
            action("复制文字", "doc.on.doc") { UIPasteboard.general.string = copyTextOf(message.content) }
            if !message.mine && message.uid > 0 {
                action("在聊天室屏蔽", "eye.slash") {
                    if model.parent(model.notes.reply)?.uid == message.uid { model.notes.reply = nil }
                    model.notes.blocked.insert(message.uid)
                }
            }
        }
        .padding(.vertical, ChogumiSpacing.xs)
        .frame(maxWidth: ChogumiControlMetrics.stateCopyMaxWidth)
        .glassEffect(.regular, in: ChogumiCornerShape(radius: ChogumiRadius.xl))
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            run()
        } label: {
            HStack {
                Text(verbatim: title)
                Spacer()
                Image(systemName: icon)
            }
            .font(ChogumiTypography.bodyReading)
            .padding(.horizontal, ChogumiSpacing.md)
            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .contentShape(.rect)
        }
    }
}
