import SwiftUI

extension EnvironmentValues {
    @Entry var commentFloorColumnWidth: CGFloat? = nil
}

/// 在同宽的楼层列表上测量一次，让后续进场的回复首次排版就能按实际列宽折叠。
/// 列宽未就绪或不在阅读列表中时，正文仍自行测量。
struct CommentFloorColumnLayout: ViewModifier {
    @State private var columnWidth: CGFloat?

    func body(content: Content) -> some View {
        content
            .environment(\.commentFloorColumnWidth, columnWidth)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                columnWidth = width.isFinite && width > 0 ? width : nil
            }
    }
}
