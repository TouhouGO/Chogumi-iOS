import ChogumiModel
import ChogumiUI
import SwiftUI

/// 收发协议、字数限制、额外操作均由调用方提供。
struct ChatComposerRow<Accessory: View>: View {
    @Binding var text: String
    @Binding var isSmileyPickerOpen: Bool
    let focus: FocusState<Bool>.Binding
    let prompt: String
    let sendLabel: String
    let isSending: Bool
    let canSend: Bool
    let send: () -> Void
    var voice: (() -> Void)? = nil
    var hasAttachment = false
    @ViewBuilder let accessory: () -> Accessory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: voice == nil ? ChogumiSpacing.xs : 0) {
            if voice == nil { smileyButton }
            TextField(
                "",
                text: $text,
                prompt: Text(verbatim: prompt).foregroundStyle(ChogumiColors.inkTertiary),
                axis: .vertical
            )
            .font(ChogumiTypography.bodyReading)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .lineLimit(1...5)
            .disabled(isSending && voice == nil)
            // 多行输入框在字号缩小时仍可能沿用原行高，只在聊天室切换字号时重新测量。
            .id(voice == nil ? nil : dynamicTypeSize)
            .focused(focus)
            .padding(.leading, voice == nil ? 0 : ChogumiSpacing.md)
            .padding(.vertical, voice == nil ? 0 : ChogumiSpacing.xs)
            .frame(minHeight: voice == nil ? InboxLayoutMetrics.pmComposerFieldMinHeight : tap)

            accessory()
            if let voice {
                smileyButton
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasAttachment && !canSend && !isSending {
                    Button("语音", systemImage: "mic", action: voice)
                        .font(ChogumiTypography.sectionTitle)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(width: tap, height: tap)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .transition(.identity)
                } else {
                    sendOrbButton.frame(width: tap, height: tap)
                        .transition(.identity)
                }
            } else {
                sendOrbButton
            }
        }
        .onChange(of: focus.wrappedValue) { _, focused in
            if focused, isSmileyPickerOpen {
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                    isSmileyPickerOpen = false
                }
            }
        }
    }

    private var tap: CGFloat {
        voice == nil ? InboxLayoutMetrics.pmComposerSendOrbSize : ChogumiControlMetrics.circularIconSide
    }

    private var smileyButton: some View {
        Button(action: toggleSmileyPicker) {
            Image(systemName: isSmileyPickerOpen ? "keyboard" : "face.smiling")
                .font(ChogumiTypography.bodyReading)
                .dynamicTypeSize(...(voice == nil ? DynamicTypeSize.accessibility5 : .xxxLarge))
                .foregroundStyle(isSmileyPickerOpen ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                .frame(
                    width: tap,
                    height: tap
                )
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(isSending && voice == nil)
        .accessibilityLabel(Text(verbatim: isSmileyPickerOpen ? "切换回键盘" : "打开表情面板"))
    }

    private var sendOrbButton: some View {
        Button {
            send()
        } label: {
            // 点击区域与底色始终是一个实体，输入栏收起时只替换内部图标。
            ZStack {
                if isSending {
                    ProgressView()
                        .controlSize(.small)
                        .tint(ChogumiColors.onAccent)
                        .transition(.identity)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(.callout, design: .default, weight: .bold))
                        .dynamicTypeSize(...(voice == nil ? DynamicTypeSize.accessibility5 : .xxxLarge))
                        .foregroundStyle(ChogumiColors.onAccent)
                        .transition(.identity)
                }
            }
            .frame(
                width: InboxLayoutMetrics.pmComposerSendOrbSize,
                height: InboxLayoutMetrics.pmComposerSendOrbSize
            )
            .background(ChogumiColors.accent, in: .circle)
            .opacity(canSend || isSending ? 1.0 : 0.34)
            .background(voice == nil ? Color.clear : ChogumiColors.canvas, in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(Text(verbatim: sendLabel))
    }

    private func toggleSmileyPicker() {
        let animation = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
        if isSmileyPickerOpen {
            withAnimation(animation) {
                isSmileyPickerOpen = false
            }
            focus.wrappedValue = true
        } else {
            focus.wrappedValue = false
            withAnimation(animation) {
                isSmileyPickerOpen = true
            }
        }
    }
}

struct ChatSmileys: View {
    @Binding var text: String
    let isSmileyPickerOpen: Bool
    let isSending: Bool

    var body: some View {
        ChogumiSmileyPicker(
            height: SmileyPickerLayoutMetrics.minPanelHeight,
            isDisabled: isSending || !isSmileyPickerOpen
        ) { code in
            text += smileyTextOf(code)
        }
        .opacity(isSmileyPickerOpen ? 1 : 0)
        .frame(
            height: isSmileyPickerOpen ? SmileyPickerLayoutMetrics.minPanelHeight : 0,
            alignment: .top
        )
        .clipped()
        .allowsHitTesting(isSmileyPickerOpen)
        .accessibilityHidden(!isSmileyPickerOpen)
    }
}
