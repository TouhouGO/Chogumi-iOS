import ChogumiUI
import SwiftUI

/// 隔离日志日期的分钟刷新，避免重新排版文章和留言列表。
struct BlogArticleMetadataLabel: View {
    let createdAtMillis: Int64
    let readingMinutes: Int
    let appTime: AppTime

    var body: some View {
        MetaText(
            BlogReadingPresentation.headerMetaParts(
                createdAtMillis: createdAtMillis,
                readingMinutes: readingMinutes,
                nowMillis: appTime.nowMillis
            ),
            font: ChogumiTypography.meta.monospacedDigit(),
            color: ChogumiColors.inkSecondary,
            lineLimit: 1
        )
    }
}
