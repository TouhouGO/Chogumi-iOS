import ChogumiModel
import ChogumiUI
import SwiftUI

/// 两种聊天只传展示内容与路由。主题菜单、公开提及与写入状态由各自页面持有。
struct ChatBubble<Content: View>: View {
    let source: String
    let contentKey: String?
    let mine: Bool
    let startsRun: Bool
    let endsRun: Bool
    let maxBubbleWidth: CGFloat
    let readingTextSize: ReadingTextSize
    let navigation: MessagesNavigationActions
    var grouped = false
    @ViewBuilder let decorate: (BBCodeView) -> Content
    @Environment(\.openURL) private var openURL

    private var corners: RectangleCornerRadii {
        let radii = PmBubbleCornerRadii.resolve(mine: mine, startsRun: startsRun, endsRun: endsRun)
        var corners = radii.rectangleCornerRadii
        if grouped && endsRun {
            if mine { corners.bottomTrailing = ChogumiRadius.sm }
            else { corners.bottomLeading = ChogumiRadius.sm }
        }
        return corners
    }

    var body: some View {
        let bubbleShape = UnevenRoundedRectangle(
            cornerRadii: corners,
            style: .continuous
        )
        let inset = grouped ? ChogumiSpacing.sm : InboxLayoutMetrics.pmBubbleHorizontalPadding
        let maxBubbleContentWidth = max(
            1,
            maxBubbleWidth - inset * 2
        )
        PmBubbleMaxWidthLayout(maxWidth: maxBubbleWidth) {
            decorate(BBCodeView(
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
            ))
            .padding(.horizontal, inset)
            .padding(.vertical, grouped ? ChogumiSpacing.xs : InboxLayoutMetrics.pmBubbleVerticalPadding)
        }
        .background {
            if mine {
                bubbleShape
                    .fill(ChogumiColors.accent)
            } else if grouped {
                bubbleShape.fill(ChogumiColors.elevated)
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
