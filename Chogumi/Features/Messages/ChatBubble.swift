import ChogumiModel
import ChogumiUI
import SwiftUI

/// 两种聊天只传展示内容与路由。主题菜单、公开提及与写入状态由各自页面持有。
struct ChatBubble: View {
    let source: String
    let contentKey: String?
    let mine: Bool
    let startsRun: Bool
    let endsRun: Bool
    let maxBubbleWidth: CGFloat
    let readingTextSize: ReadingTextSize
    let navigation: MessagesNavigationActions
    @Environment(\.openURL) private var openURL

    var body: some View {
        let radii = PmBubbleCornerRadii.resolve(mine: mine, startsRun: startsRun, endsRun: endsRun)
        let bubbleShape = UnevenRoundedRectangle(
            cornerRadii: radii.rectangleCornerRadii,
            style: .continuous
        )
        let maxBubbleContentWidth = max(
            1,
            maxBubbleWidth - InboxLayoutMetrics.pmBubbleHorizontalPadding * 2
        )
        PmBubbleMaxWidthLayout(maxWidth: maxBubbleWidth) {
            BBCodeView(
                source: source,
                contentKey: contentKey,
                textSize: readingTextSize,
                readingRole: .compact,
                foregroundColor: mine ? ChogumiColors.onAccent : nil,
                linkColor: mine ? ChogumiColors.onAccent : nil,
                expandsToFullWidth: false,
                measuredWidth: maxBubbleContentWidth,
                onRoute: navigation.onOpenRoute,
                onOpenExternalURL: { navigation.openExternal($0, fallback: openURL) }
            )
            .padding(.horizontal, InboxLayoutMetrics.pmBubbleHorizontalPadding)
            .padding(.vertical, InboxLayoutMetrics.pmBubbleVerticalPadding)
        }
        .background {
            if mine {
                bubbleShape
                    .fill(ChogumiColors.accent)
            } else {
                bubbleShape
                    .fill(ChogumiColors.surface)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
        }
        .contentShape(bubbleShape)
    }
}
