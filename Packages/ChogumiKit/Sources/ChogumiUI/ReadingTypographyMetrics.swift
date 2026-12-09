import ChogumiModel
import SwiftUI

// MARK: - 全应用社区与阅读排版语义角色

/// 社区与阅读正文的语义排版角色（决定行距、字距与段间距档位）：
/// - `.article`：话题 `#1` 主帖、日志长评正文（Apple HIG 宽松行距 ≈1.70×，段距 `16pt`）；
/// - `.comment`：讨论回复楼层、单集讨论、目录/日志/角色留言、作品吐槽与动态详情（≈1.59×，段距 `12pt`）；
/// - `.compact`：动态流内短评、作品/角色简介、个人简介与站内短信气泡（≈1.48×，段距 `10pt`）。
public enum ChogumiReadingRole: String, CaseIterable, Sendable, Equatable, Hashable {
    case article
    case comment
    case compact
}

// MARK: - 全应用社区与阅读排版唯一常数真源

/// 社区与阅读界面共享的侧边距、行距、字距、段间距、富媒体块内边距与楼层节奏唯一真源。
///
/// 全工程 `BBCodeView`、`CommentFloorMetrics`、`ReaderLayoutMetrics`、`CommunityLayoutMetrics`、
/// `TimelineLayoutMetrics` 与各阅读/社区页面均直接引用此处常数，严禁零散硬编码魔数。
public enum ChogumiReadingMetrics {
    // MARK: 1. 页面与社区流统一侧边距（对齐 Apple HIG iPhone 可读边栏）

    /// 全社区与阅读页统一水平侧边距（`20pt`）。
    public nonisolated static let horizontalMargin: CGFloat = ChogumiSpacing.lg

    // MARK: 2. 标题与正文行距、字距（随 ReadingTextSize 与角色联动）

    /// 长篇与帖子大标题行距（如话题标题、日志标题）。
    public nonisolated static let articleTitleLineSpacing: CGFloat = ChogumiSpacing.xxs
    /// 话题与日志大标题底部留白。
    public nonisolated static let articleTitleBottomPadding: CGFloat = ChogumiSpacing.sm
    /// 社区帖子流双行标题行距。
    public nonisolated static let feedTitleLineSpacing: CGFloat = 3

    /// 按阅读字号档位与排版角色计算的统一行距（纯文本段落与含行内表情的流式段落共用同一真源）。
    public nonisolated static func lineSpacing(
        for textSize: ReadingTextSize,
        role: ChogumiReadingRole
    ) -> CGFloat {
        switch role {
        case .article:
            switch textSize {
            case .small: 7
            case .standard: 8
            case .large: 9
            }
        case .comment:
            switch textSize {
            case .small: 5
            case .standard: 6
            case .large: 7
            }
        case .compact:
            switch textSize {
            case .small: 3.5
            case .standard: 4
            case .large: 5
            }
        }
    }

    /// 正文汉字微字距（仅长文与楼层正文启用克制呼吸；时间戳、楼层号与计数恒为 `0`）。
    public nonisolated static func bodyTracking(for role: ChogumiReadingRole) -> CGFloat {
        switch role {
        case .article, .comment: 0.2
        case .compact: 0
        }
    }

    // MARK: 3. BBCode 段落与富媒体块节奏

    /// 连续自然段之间的垂直段间距。
    public nonisolated static func paragraphSpacing(for role: ChogumiReadingRole) -> CGFloat {
        switch role {
        case .article: ChogumiSpacing.md
        case .comment: ChogumiSpacing.sm
        case .compact: 10
        }
    }

    /// 富媒体块（引用、代码块、列表、图片、社区组件插件块）与相邻块的推荐间距。
    public nonisolated static let richBlockSpacing: CGFloat = 14
    /// 引用块水平内边距。
    public nonisolated static let quoteHorizontalPadding: CGFloat = 14
    /// 引用块垂直内边距。
    public nonisolated static let quoteVerticalPadding: CGFloat = ChogumiSpacing.sm
    /// 引用块左侧竖条宽度。
    public nonisolated static let quoteBarWidth: CGFloat = 2.5
    /// 引用块竖条与正文间距。
    public nonisolated static let quoteBarGap: CGFloat = 10
    /// 代码块内边距。
    public nonisolated static let codeBlockPadding: CGFloat = 14
    /// 列表项纵向间距。
    public nonisolated static let listItemSpacing: CGFloat = ChogumiSpacing.xs
    /// 列表竖标与内容间距。
    public nonisolated static let listBulletGap: CGFloat = 10
    /// 列表左缩进。
    public nonisolated static let listLeadingPadding: CGFloat = ChogumiSpacing.xxs
    /// `[indent]` 块缩进（与统一侧边距同档 `20pt`）。
    public nonisolated static let indentWidth: CGFloat = horizontalMargin

    // MARK: 4. 评论楼层与楼中楼几何尺度

    /// 主楼作者正圆头像边长（与动态流作者头像统一 `36pt`）。
    public nonisolated static let floorMainAvatarSize: CGFloat = 36
    /// 楼中楼作者正圆头像边长。
    public nonisolated static let floorReplyAvatarSize: CGFloat = 26
    /// 楼层头像与作者信息列间距。
    public nonisolated static let floorAvatarGap: CGFloat = ChogumiSpacing.sm
    /// 主楼垂直内边距。
    public nonisolated static let floorVerticalPadding: CGFloat = 18
    /// 楼中楼垂直内边距。
    public nonisolated static let replyVerticalPadding: CGFloat = ChogumiSpacing.sm
    /// 主楼头部到正文的垂直间距。
    public nonisolated static let floorHeaderToBodyGap: CGFloat = ChogumiSpacing.sm
    /// 楼中楼头部到正文的垂直间距。
    public nonisolated static let replyHeaderToBodyGap: CGFloat = ChogumiSpacing.xs
    /// 正文到底部贴贴芯片行的间距。
    public nonisolated static let floorBodyToReactionsGap: CGFloat = ChogumiSpacing.sm
    /// 楼中楼串与主楼之间的顶部间距。
    public nonisolated static let replyThreadTopGap: CGFloat = ChogumiSpacing.xs
    /// 楼中楼相对左侧 2pt 竖轨的内缩宽度。
    public nonisolated static let replyIndent: CGFloat = ChogumiSpacing.md
    /// 楼层作者昵称字阶（15pt `.subheadline semibold`，与动态流一致并高于 `13pt` 时间戳）。
    public static let floorAuthorFont: Font = ChogumiTypography.body.weight(.semibold)

    // MARK: 5. 社区讨论流与动态流节奏

    /// 社区讨论流（超展开 / 小组 / 我的帖子）通栏行垂直内边距。
    public nonisolated static let communityRowVerticalPadding: CGFloat = ChogumiSpacing.md
    /// 社区讨论流行内三层间距。
    public nonisolated static let communityRowInnerSpacing: CGFloat = ChogumiSpacing.xs
    /// 动态流同作者区块垂直内边距。
    public nonisolated static let timelineGroupVerticalPadding: CGFloat = ChogumiSpacing.md
    /// 动态流作者眉栏到首条动态内容的间距。
    public nonisolated static let timelineFirstEntryTopGap: CGFloat = ChogumiSpacing.xs
    /// 评论区「全部回复」节头顶部留白。
    public nonisolated static let sectionHeaderTopPadding: CGFloat = ChogumiSpacing.lg
    /// 评论区「全部回复」节头底部留白。
    public nonisolated static let sectionHeaderBottomPadding: CGFloat = ChogumiSpacing.sm
}
