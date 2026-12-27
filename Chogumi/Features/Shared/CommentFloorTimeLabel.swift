import ChogumiUI
import SwiftUI

/// 仅此处观察整分钟变化，避免刷新时间时重建楼层的正文、引用和贴贴。
struct CommentFloorTimeLabel: View {
    let header: CommentFloorHeaderPresentation
    let appTime: AppTime

    var body: some View {
        Text(verbatim: header.timeText(nowMillis: appTime.nowMillis))
    }
}
