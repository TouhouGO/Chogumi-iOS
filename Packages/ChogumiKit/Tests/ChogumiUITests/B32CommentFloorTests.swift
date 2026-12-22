import ChogumiModel
import ChogumiUI
import Foundation
import XCTest
#if canImport(UIKit)
import UIKit
#endif

final class B32CommentFloorTests: XCTestCase {
    private static let forbiddenMiddleDots: Set<Character> = ["·", "•", "・", "⋅", "∙", "‧", "･"]

    private static func makeSampleComment(
        id: Int = 1001,
        creatorId: Int = 42,
        creatorNickname: String = "芙莉莲",
        creatorUsername: String = "frieren",
        creatorAvatar: String? = "https://lain.bgm.tv/pic/user/l/000/00/00/42.jpg",
        content: String = "这一话分镜与配乐都太稳了。",
        createdAtMillis: Int64 = 1_764_000_000_000,
        state: CommentState = .normal,
        reactions: [CommentReactionBo] = [],
        collection: CommentCollectionBo? = nil
    ) -> CommentItemBo {
        CommentItemBo(
            id: id,
            mainId: 100,
            relatedId: 0,
            creatorId: creatorId,
            creatorNickname: creatorNickname,
            creatorUsername: creatorUsername,
            creatorAvatar: creatorAvatar,
            content: content,
            createdAtMillis: createdAtMillis,
            state: state,
            reactions: reactions,
            collection: collection
        )
    }

    // MARK: - 1. 贴贴两行网格几何（8 -> 4×2，12 -> 6×2）

    func testReactionGridLayoutGeometryAndBalancedRows() {
        XCTAssertEqual(ReactionGridLayout.rows, 2)
        XCTAssertEqual(ReactionGridLayout.cellSize, 44)
        XCTAssertEqual(ReactionGridLayout.smileySize, 24)

        XCTAssertEqual(ReactionGridLayout.columns(for: 0), 1)
        XCTAssertEqual(ReactionGridLayout.columns(for: 1), 1)
        XCTAssertEqual(ReactionGridLayout.columns(for: 7), 4)
        XCTAssertEqual(ReactionGridLayout.columns(for: 8), 4)
        XCTAssertEqual(ReactionGridLayout.columns(for: 9), 5)
        XCTAssertEqual(ReactionGridLayout.columns(for: 12), 6)

        // 作品吐槽 8 表情 -> 4×2
        let subjectRows = ReactionGridLayout.rows(for: subjectCollectReactions)
        XCTAssertEqual(subjectRows.count, 2)
        XCTAssertEqual(subjectRows[0].count, 4)
        XCTAssertEqual(subjectRows[1].count, 4)
        XCTAssertEqual(subjectRows.flatMap { $0 }, subjectCollectReactions)

        // 讨论/单集 12 表情 -> 6×2
        let commonRows = ReactionGridLayout.rows(for: commonReactions)
        XCTAssertEqual(commonRows.count, 2)
        XCTAssertEqual(commonRows[0].count, 6)
        XCTAssertEqual(commonRows[1].count, 6)
        XCTAssertEqual(commonRows.flatMap { $0 }, commonReactions)
        XCTAssertEqual(ReactionGridLayout.gridWidth(for: commonReactions.count), 280)

        // 空数组与奇数数组平衡拆分
        XCTAssertTrue(ReactionGridLayout.rows(for: []).isEmpty)
        let oddRows = ReactionGridLayout.rows(for: [0, 54, 62, 79, 80, 85, 88])
        XCTAssertEqual(oddRows.count, 2)
        XCTAssertEqual(oddRows[0], [0, 54, 62, 79])
        XCTAssertEqual(oddRows[1], [80, 85, 88])

        // 全部常规与吐槽反应值都能映射至真实 Bangumi 表情 code
        for value in commonReactions {
            XCTAssertNotNil(SmileyCatalog.code(ofReaction: value), "Missing smiley code for reaction \(value)")
        }
        for value in subjectCollectReactions {
            XCTAssertNotNil(SmileyCatalog.code(ofReaction: value), "Missing smiley code for subject reaction \(value)")
        }
    }

    // MARK: - 2. 有效贴贴过滤（空数组与零计数不渲染任何芯片）

    func testActiveReactionsFilteringReturnsEmptyWhenZeroCount() {
        XCTAssertTrue(ReactionGridLayout.activeReactions(from: []).isEmpty)

        let zeroOnly = [
            CommentReactionBo(value: 0, others: [], selected: false),
            CommentReactionBo(value: 79, others: [], selected: false),
        ]
        XCTAssertTrue(ReactionGridLayout.activeReactions(from: zeroOnly).isEmpty)

        let mixed = [
            CommentReactionBo(value: 0, others: [], selected: false),
            CommentReactionBo(
                value: 54,
                others: [ReactionUserBo(id: 1, username: "alice", nickname: "Alice")],
                selected: false
            ),
            CommentReactionBo(value: 104, others: [], selected: true),
        ]
        let active = ReactionGridLayout.activeReactions(from: mixed)
        XCTAssertEqual(active.map(\.value), [54, 104])
        XCTAssertEqual(active.map(\.count), [1, 1])
    }

    // MARK: - 3. 楼层头部投影：状态紧跟昵称、时间在昵称下方、右上角评分受 publicRatings 门控、零中点零逗号

    func testTimeLabelCanAdvanceWithoutRebuildingTheHeader() {
        let createdAt: Int64 = 1_764_000_000_000
        let header = CommentFloorHeaderPresentation(item: Self.makeSampleComment(createdAtMillis: createdAt))
        XCTAssertEqual(header.timeText(nowMillis: createdAt + 59_999), "刚刚")
        XCTAssertEqual(header.timeText(nowMillis: createdAt + 60_000), "1 分钟前")
        XCTAssertEqual(header.timeText(nowMillis: createdAt + 3_600_000), "1 小时前")

        for isReply in [false, true] {
            let missing = CommentFloorHeaderPresentation(
                item: Self.makeSampleComment(createdAtMillis: 0),
                isReply: isReply
            )
            XCTAssertFalse(missing.showsInlineTime)
            XCTAssertFalse(missing.showsSublineTime)
            XCTAssertEqual(missing.timeText(nowMillis: createdAt), "")
        }
    }

    func testCommentBodyWidthTracksColumnAndReplyIndent() {
        for isReply in [false, true] {
            let inset = 2 * CommentFloorMetrics.horizontalPadding + (isReply ? CommentFloorMetrics.replyIndent : 0)
            for columnWidth: CGFloat in [320, 393, 440, 852] {
                XCTAssertEqual(
                    CommentFloorMetrics.bodyWidth(columnWidth: columnWidth, isReply: isReply),
                    columnWidth - inset
                )
            }
            for invalid: CGFloat? in [nil, .nan, .infinity, 0, inset, inset + 1] {
                XCTAssertNil(CommentFloorMetrics.bodyWidth(columnWidth: invalid, isReply: isReply))
            }
        }
    }

    func testSubjectCommentHeaderPlacementAndPublicRatingsGate() {
        let nowMillis: Int64 = 1_764_007_200_000
        let twoHoursAgo = nowMillis - 2 * 3_600_000
        let item = Self.makeSampleComment(
            createdAtMillis: twoHoursAgo,
            collection: CommentCollectionBo(type: .done, rate: 9)
        )

        let withRatings = CommentFloorHeaderPresentation(
            item: item,
            subjectType: .anime,
            opCreatorId: nil,
            floorNumber: nil,
            isReply: false,
            publicRatings: true
        )
        XCTAssertEqual(withRatings.userName, "芙莉莲")
        XCTAssertEqual(withRatings.userKey, "frieren")
        XCTAssertFalse(withRatings.isOP)
        XCTAssertEqual(withRatings.collectionStatusLabel, "看过")
        XCTAssertEqual(withRatings.timeText(nowMillis: nowMillis), "2 小时前")
        XCTAssertTrue(withRatings.showsSublineTime)
        XCTAssertFalse(withRatings.showsInlineTime)
        XCTAssertEqual(withRatings.topRightRatingText, "★ 9")
        XCTAssertNil(withRatings.floorNumberText)

        // 专注模式关闭公共评分时隐藏右上角星级，保留收藏状态胶囊与日期
        let hiddenRatings = CommentFloorHeaderPresentation(
            item: item,
            subjectType: .book,
            opCreatorId: nil,
            floorNumber: nil,
            isReply: false,
            publicRatings: false
        )
        XCTAssertEqual(hiddenRatings.collectionStatusLabel, "读过")
        XCTAssertNil(hiddenRatings.topRightRatingText)
        XCTAssertTrue(hiddenRatings.showsSublineTime)

        // 未打分（rate == 0）或未知收藏状态不输出无效徽标
        let unratedItem = Self.makeSampleComment(
            createdAtMillis: twoHoursAgo,
            collection: CommentCollectionBo(type: .unknown, rate: 0)
        )
        let unratedHeader = CommentFloorHeaderPresentation(
            item: unratedItem,
            subjectType: .anime,
            publicRatings: true
        )
        XCTAssertNil(unratedHeader.collectionStatusLabel)
        XCTAssertNil(unratedHeader.topRightRatingText)
    }

    func testThreadedFloorAndSubReplyHeaderZeroDotsZeroCommas() {
        let nowMillis: Int64 = 1_764_007_200_000
        let tenMinutesAgo = nowMillis - 10 * 60_000
        let anchor = Self.makeSampleComment(
            id: 2001,
            creatorId: 99,
            creatorNickname: "菲伦",
            creatorUsername: "fern",
            createdAtMillis: tenMinutesAgo
        )

        let mainHeader = CommentFloorHeaderPresentation(
            item: anchor,
            opCreatorId: 99,
            floorNumber: 1200,
            isReply: false,
            publicRatings: true
        )
        XCTAssertTrue(mainHeader.isOP)
        XCTAssertEqual(mainHeader.floorNumberText, "#1200")
        XCTAssertTrue(mainHeader.showsSublineTime)
        XCTAssertFalse(mainHeader.showsInlineTime)
        XCTAssertNil(mainHeader.topRightRatingText)

        let replyHeader = CommentFloorHeaderPresentation(
            item: anchor,
            opCreatorId: 77,
            floorNumber: 1200,
            replyIndex: 3,
            isReply: true,
            publicRatings: true
        )
        XCTAssertFalse(replyHeader.isOP)
        XCTAssertEqual(replyHeader.floorNumberText, "#1200-3")
        XCTAssertTrue(replyHeader.showsInlineTime)
        XCTAssertFalse(replyHeader.showsSublineTime)

        // 零中点、零千分位逗号不变量校验
        let renderedFields = [
            mainHeader.userName,
            mainHeader.collectionStatusLabel,
            mainHeader.timeText(nowMillis: nowMillis),
            mainHeader.topRightRatingText,
            mainHeader.floorNumberText,
            replyHeader.timeText(nowMillis: nowMillis),
            replyHeader.floorNumberText,
        ].compactMap { $0 }

        for field in renderedFields {
            XCTAssertFalse(
                field.contains(where: { Self.forbiddenMiddleDots.contains($0) }),
                "Forbidden middle-dot found in: \(field)"
            )
            XCTAssertFalse(
                field.contains(","),
                "Unexpected comma found in: \(field)"
            )
        }
    }

    // MARK: - 4. 楼中楼默认显示 2 条与深链目标自动展开

    func testSubRepliesDefaultLimitAndHighlightAutoExpansion() {
        let replies = (1...5).map { idx in
            Self.makeSampleComment(id: 500 + idx, creatorNickname: "用户 \(idx)")
        }

        let collapsed = CommentFloorRepliesPresentation(replies: replies)
        XCTAssertEqual(collapsed.visibleReplies.map(\.id), [501, 502])
        XCTAssertEqual(collapsed.hiddenCount, 3)
        XCTAssertTrue(collapsed.canToggleExpansion)
        XCTAssertFalse(collapsed.isExpanded)
        XCTAssertFalse(collapsed.isAutoExpandedForHighlight)
        XCTAssertEqual(collapsed.toggleButtonTitle, "展开其余 3 条回复")

        // 深链命中第 4 条（位于折叠区内）时自动展开
        let autoExpanded = CommentFloorRepliesPresentation(
            replies: replies,
            highlightedPostId: 504
        )
        XCTAssertEqual(autoExpanded.visibleReplies.map(\.id), [501, 502, 503, 504, 505])
        XCTAssertTrue(autoExpanded.isExpanded)
        XCTAssertTrue(autoExpanded.isAutoExpandedForHighlight)
        XCTAssertEqual(autoExpanded.toggleButtonTitle, "收起回复")

        // 用户手动收起覆盖自动展开
        let userCollapsed = CommentFloorRepliesPresentation(
            replies: replies,
            userExpandedOverride: false,
            highlightedPostId: 504
        )
        XCTAssertEqual(userCollapsed.visibleReplies.count, 2)
        XCTAssertFalse(userCollapsed.isExpanded)
    }

    // MARK: - 5. 列表外展开态存储行为

    @MainActor
    func testFloorExpansionStorePersistsAcrossStateToggles() {
        let store = CommentFloorExpansionStore()
        XCTAssertFalse(store.isBodyExpanded(itemId: 10))
        store.toggleBodyExpanded(itemId: 10)
        XCTAssertTrue(store.isBodyExpanded(itemId: 10))
        store.toggleBodyExpanded(itemId: 10)
        XCTAssertFalse(store.isBodyExpanded(itemId: 10))

        XCTAssertFalse(store.isFoldedExpanded(itemId: 11))
        store.expandFolded(itemId: 11)
        XCTAssertTrue(store.isFoldedExpanded(itemId: 11))

        XCTAssertNil(store.replyExpansionOverride(anchorId: 12))
        store.setReplyExpansionOverride(true, anchorId: 12)
        XCTAssertEqual(store.replyExpansionOverride(anchorId: 12), true)
    }

    // MARK: - 6. 引用条剧透遮罩脱敏与手动收起后引用跳转自动展开

    func testQuotePresentationMasksClosedAndTruncatedSpoilersInExtractedPreview() {
        let split = splitLeadingQuote("[quote][b]Alice[/b] 说: 结局是 [mask]镜莲华真相[/mask] 太刀了[/quote]\n同意")
        XCTAssertNotNil(split.quote)
        let presentation = CommentFloorQuotePresentation(quote: split.quote!)
        XCTAssertEqual(presentation.author, "Alice")
        XCTAssertEqual(presentation.excerpt, "结局是 ██ 太刀了")
        XCTAssertFalse(presentation.excerpt.contains("镜莲华真相"))

        // 80 字截断导致末尾 [mask] 未闭合时同样不得泄漏剧透原文
        let truncated = CommentFloorQuotePresentation(
            quote: QuoteHeader(author: "Bob", excerpt: "前情提要 [b]重点[/b] [mask]未闭合剧透")
        )
        XCTAssertEqual(truncated.excerpt, "前情提要 重点 ██")
        XCTAssertFalse(truncated.excerpt.contains("未闭合剧透"))
    }

    @MainActor
    func testExpandRepliesIfNeededForTargetOverridesExplicitManualCollapse() {
        let replies = (1...5).map { idx in
            Self.makeSampleComment(id: 500 + idx, creatorNickname: "用户 \(idx)")
        }
        let store = CommentFloorExpansionStore()
        store.setReplyExpansionOverride(false, anchorId: 100)

        store.expandRepliesIfNeededForTarget(postId: 504, anchorId: 100, replies: replies)
        let projected = CommentFloorRepliesPresentation(
            replies: replies,
            userExpandedOverride: store.replyExpansionOverride(anchorId: 100),
            highlightedPostId: 504
        )
        XCTAssertTrue(projected.isExpanded)
        XCTAssertEqual(projected.visibleReplies.map(\.id), [501, 502, 503, 504, 505])
    }

    // MARK: - 7. 楼层正文整行/多图折叠触发器投影（零中点、零逗号、半角数字空格）

    func testCommentFloorCollapseTogglePresentationFormatsTextAndHiddenImageHints() {
        XCTAssertEqual(CommentFloorMetrics.collapsedBodyLineLimit, 6)
        XCTAssertEqual(CommentFloorMetrics.collapsedBodyMaxImages, 1)

        // 未截断楼层不显示折叠触发器。
        let notTruncated = CommentFloorCollapseTogglePresentation(
            isExpanded: false,
            summary: BBCodeCollapseSummary(isTruncated: false, visibleImageCount: 1, hiddenImageCount: 0)
        )
        XCTAssertFalse(notTruncated.isVisible)
        XCTAssertNil(notTruncated.hiddenImagesHint)

        // 纯文字超 6 行折叠态：显示「展开全文」与向下箭头，不展示图片计数。
        let textCollapsed = CommentFloorCollapseTogglePresentation(
            isExpanded: false,
            summary: BBCodeCollapseSummary(isTruncated: true, visibleImageCount: 0, hiddenImageCount: 0)
        )
        XCTAssertTrue(textCollapsed.isVisible)
        XCTAssertEqual(textCollapsed.title, "展开全文")
        XCTAssertEqual(textCollapsed.symbolName, "chevron.down")
        XCTAssertNil(textCollapsed.hiddenImagesHint)

        // 多图折叠态（如 1201 张隐藏图测试零千分位逗号）：显示「还有 1201 张图片」，无中点、无逗号、数字前后半角空格。
        let imageCollapsed = CommentFloorCollapseTogglePresentation(
            isExpanded: false,
            summary: BBCodeCollapseSummary(isTruncated: true, visibleImageCount: 1, hiddenImageCount: 1201)
        )
        XCTAssertTrue(imageCollapsed.isVisible)
        XCTAssertEqual(imageCollapsed.title, "展开全文")
        XCTAssertEqual(imageCollapsed.symbolName, "chevron.down")
        XCTAssertEqual(imageCollapsed.hiddenImagesHint, "还有 1201 张图片")
        XCTAssertEqual(imageCollapsed.accessibilityLabel, "展开全文，还有 1201 张图片")

        // 展开态切换为「收起」与向上箭头，隐藏图片计数提示收起。
        let expanded = CommentFloorCollapseTogglePresentation(
            isExpanded: true,
            summary: BBCodeCollapseSummary(isTruncated: true, visibleImageCount: 1, hiddenImageCount: 2)
        )
        XCTAssertTrue(expanded.isVisible)
        XCTAssertEqual(expanded.title, "收起")
        XCTAssertEqual(expanded.symbolName, "chevron.up")
        XCTAssertNil(expanded.hiddenImagesHint)

        for field in [
            textCollapsed.title,
            imageCollapsed.title,
            imageCollapsed.hiddenImagesHint ?? "",
            imageCollapsed.accessibilityLabel,
            expanded.title,
        ] {
            XCTAssertFalse(
                field.contains(where: { Self.forbiddenMiddleDots.contains($0) }),
                "Forbidden middle-dot found in: \(field)"
            )
            XCTAssertFalse(
                field.contains(","),
                "Unexpected comma found in: \(field)"
            )
        }
    }

    // MARK: - 8. 楼层长按审核（举报发言 / 绝交）全 7 类评论区可见性与目标投影

    func testFloorModerationPresentationAcrossAllSevenSurfacesAndGating() {
        let otherItem = Self.makeSampleComment(
            id: 5001,
            creatorId: 42,
            creatorNickname: "芙莉莲",
            creatorUsername: "frieren"
        )

        // 1. 小组话题与作品讨论版：主楼（isOpeningPost = true）举报话题 ID，回复举报楼层 ID
        let groupOpening = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .topic(type: .group, topicId: 777),
            isOpeningPost: true,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertTrue(groupOpening.canReport)
        XCTAssertTrue(groupOpening.canBlock)
        XCTAssertEqual(groupOpening.reportTarget, ReportTarget(type: .groupTopic, id: 777))

        let groupReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .topic(type: .group, topicId: 777),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(groupReply.reportTarget, ReportTarget(type: .groupReply, id: 5001))

        let subjectOpening = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .topic(type: .subject, topicId: 888),
            isOpeningPost: true,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(subjectOpening.reportTarget, ReportTarget(type: .subjectTopic, id: 888))

        let subjectReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .topic(type: .subject, topicId: 888),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(subjectReply.reportTarget, ReportTarget(type: .subjectReply, id: 5001))

        // 2. 日志留言
        let blogReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .blog(blogId: 301),
            isOpeningPost: false,
            authenticatedUserId: nil, // 游客态同样展示入口，点击走 LoginGate
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(blogReply.reportTarget, ReportTarget(type: .blogReply, id: 5001))
        XCTAssertTrue(blogReply.canBlock)

        // 3. 目录留言
        let indexReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .index(indexId: 401),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(indexReply.reportTarget, ReportTarget(type: .indexReply, id: 5001))
        XCTAssertTrue(indexReply.canBlock)

        // 4. 单集讨论
        let episodeReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .episode(episodeId: 501),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(episodeReply.reportTarget, ReportTarget(type: .episodeReply, id: 5001))
        XCTAssertTrue(episodeReply.canBlock)

        // 5. 动态回复
        let timelineReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .timeline(timelineId: 601),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(timelineReply.reportTarget, ReportTarget(type: .timelineReply, id: 5001))
        XCTAssertTrue(timelineReply.canBlock)

        // 6. 角色与人物留言
        let characterReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .mono(type: .character, id: 701),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(characterReply.reportTarget, ReportTarget(type: .characterReply, id: 5001))
        XCTAssertTrue(characterReply.canBlock)

        let personReply = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .mono(type: .person, id: 702),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertEqual(personReply.reportTarget, ReportTarget(type: .personReply, id: 5001))
        XCTAssertTrue(personReply.canBlock)

        // 7. 作品吐槽（.subjectComments）：服务端无对应举报类型，仅展示绝交、不展示举报
        let subjectComment = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .subjectComments(subjectId: 901),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertFalse(subjectComment.canReport)
        XCTAssertNil(subjectComment.reportTarget)
        XCTAssertTrue(subjectComment.canBlock)
        XCTAssertTrue(subjectComment.hasAnyAction)

        // 本人楼层（isOwn == true 或 authenticatedUserId == creatorId）均不展示举报与绝交
        let ownByFlag = CommentItemBo(
            id: 5002,
            mainId: 100,
            relatedId: 0,
            creatorId: 42,
            creatorNickname: "芙莉莲",
            creatorUsername: "frieren",
            creatorAvatar: nil,
            content: "我自己的回复",
            createdAtMillis: 1_764_000_000_000,
            state: .normal,
            isOwn: true
        )
        let ownFlagPresentation = CommentFloorModerationPresentation(
            item: ownByFlag,
            surface: .episode(episodeId: 501),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertFalse(ownFlagPresentation.hasAnyAction)

        let ownIdPresentation = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .episode(episodeId: 501),
            isOpeningPost: false,
            authenticatedUserId: 42,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertFalse(ownIdPresentation.hasAnyAction)

        // 空用户名、关闭社区或无处理器时均隐藏
        let emptyUsernameItem = Self.makeSampleComment(id: 5003, creatorUsername: "   ")
        let emptyUserPresentation = CommentFloorModerationPresentation(
            item: emptyUsernameItem,
            surface: .episode(episodeId: 501),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: true
        )
        XCTAssertFalse(emptyUserPresentation.hasAnyAction)

        let communityDisabled = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .episode(episodeId: 501),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: false,
            hasHandler: true
        )
        XCTAssertFalse(communityDisabled.hasAnyAction)

        let noHandler = CommentFloorModerationPresentation(
            item: otherItem,
            surface: .episode(episodeId: 501),
            isOpeningPost: false,
            authenticatedUserId: 999,
            communityEnabled: true,
            hasHandler: false
        )
        XCTAssertFalse(noHandler.hasAnyAction)
    }

    func testModerationReportDraftDynamicTitlesCommentCapAndFreeze() {
        let userDraft = ModerationReportDraft(
            target: userReportTargetOf(userId: 42),
            displayName: "芙莉莲"
        )
        XCTAssertEqual(userDraft.sheetTitle, "举报 芙莉莲")
        XCTAssertFalse(userDraft.canSubmit)

        var floorDraft = ModerationReportDraft(
            target: ReportTarget(type: .episodeReply, id: 5001),
            displayName: "芙莉莲"
        )
        XCTAssertEqual(floorDraft.sheetTitle, "举报 芙莉莲 的发言")
        XCTAssertFalse(floorDraft.canSubmit)

        // 选定原因后允许提交
        floorDraft.selectReason(.spoiler)
        XCTAssertTrue(floorDraft.canSubmit)

        // 超过 2000 字自动截断
        let longText = String(repeating: "剧", count: 2300)
        floorDraft.updateComment(longText)
        XCTAssertEqual(floorDraft.comment.count, ModerationReportDraft.maxCommentLength)
        XCTAssertEqual(ModerationReportDraft.maxCommentLength, 2000)

        // 提交中冻结表单编辑
        floorDraft.isSubmitting = true
        XCTAssertFalse(floorDraft.canSubmit)
        floorDraft.selectReason(.spam)
        XCTAssertEqual(floorDraft.selectedReason, .spoiler)
        floorDraft.updateComment("覆盖")
        XCTAssertEqual(floorDraft.comment.count, 2000)

        // 原地确认态不可重复提交
        floorDraft.isSubmitting = false
        floorDraft.submittedMessage = "已收到举报"
        XCTAssertFalse(floorDraft.canSubmit)
        XCTAssertTrue(floorDraft.isFormFrozen)

        let blockConfirm = ModerationBlockConfirm(username: "frieren", displayName: "芙莉莲")
        XCTAssertEqual(blockConfirm.dialogTitle, "与「芙莉莲」绝交？")
    }

    // MARK: - 9. 楼层长按浮层紧凑 1×1 锚点与严格纵向箭头几何（防超长主帖侧箭压窄裁切）

    func testPopoverAnchorResolvesCompactVerticalAnchorForTallFloorAndEdgeTaps() {
        // 1. 超长主帖（400×2200）在视口上半区按压 -> 1×1 锚点落在按压处，向下弹出（arrowEdge = .top）。
        let upper = CommentFloorPopoverAnchor.resolve(
            pressLocation: CGPoint(x: 210, y: 740),
            pressYInViewport: 220,
            floorSize: CGSize(width: 400, height: 2200),
            viewportHeight: 840
        )
        XCTAssertEqual(upper.rect.width, 1, accuracy: 1e-6)
        XCTAssertEqual(upper.rect.height, 1, accuracy: 1e-6)
        XCTAssertEqual(upper.rect.origin.x, 210, accuracy: 1e-6)
        XCTAssertEqual(upper.rect.origin.y, 740, accuracy: 1e-6)
        XCTAssertEqual(upper.arrowEdge, .top)

        // 2. 视口下半区按压 -> 向上弹出（arrowEdge = .bottom），永不退化为左右侧箭头。
        let lower = CommentFloorPopoverAnchor.resolve(
            pressLocation: CGPoint(x: 320, y: 1200),
            pressYInViewport: 660,
            floorSize: CGSize(width: 400, height: 2200),
            viewportHeight: 840
        )
        XCTAssertEqual(lower.rect.width, 1, accuracy: 1e-6)
        XCTAssertEqual(lower.rect.height, 1, accuracy: 1e-6)
        XCTAssertEqual(lower.rect.origin.x, 320, accuracy: 1e-6)
        XCTAssertEqual(lower.rect.origin.y, 1200, accuracy: 1e-6)
        XCTAssertEqual(lower.arrowEdge, .bottom)

        // 3. 左右贴边按压自动内收至安全水平内边距（24pt）。
        let leftEdge = CommentFloorPopoverAnchor.resolve(
            pressLocation: CGPoint(x: 2, y: 80),
            pressYInViewport: 180,
            floorSize: CGSize(width: 390, height: 300),
            viewportHeight: 800
        )
        XCTAssertEqual(leftEdge.rect.origin.x, CommentFloorPopoverAnchor.horizontalEdgeInset, accuracy: 1e-6)

        let rightEdge = CommentFloorPopoverAnchor.resolve(
            pressLocation: CGPoint(x: 388, y: 80),
            pressYInViewport: 180,
            floorSize: CGSize(width: 390, height: 300),
            viewportHeight: 800
        )
        XCTAssertEqual(
            rightEdge.rect.origin.x,
            390 - CommentFloorPopoverAnchor.horizontalEdgeInset,
            accuracy: 1e-6
        )

        // 4. 较矮视口正中按压（上下剩余均略小于估算浮层高）时，在楼层范围内做最小幅纵向微调留足空间。
        let middleShortViewport = CommentFloorPopoverAnchor.resolve(
            pressLocation: CGPoint(x: 200, y: 500),
            pressYInViewport: 350,
            floorSize: CGSize(width: 375, height: 1200),
            viewportHeight: 700,
            estimatedPopoverHeight: 420
        )
        XCTAssertEqual(middleShortViewport.arrowEdge, .top)
        XCTAssertEqual(middleShortViewport.rect.origin.y, 430, accuracy: 1e-6)

        // 5. VoiceOver 无障碍操作（无触点坐标）锚在楼层上部居中且仍为 1×1 纵向箭头。
        let voiceOver = CommentFloorPopoverAnchor.resolve(
            pressLocation: nil,
            pressYInViewport: nil,
            floorSize: CGSize(width: 400, height: 1500),
            viewportHeight: 840
        )
        XCTAssertEqual(voiceOver.rect.width, 1, accuracy: 1e-6)
        XCTAssertEqual(voiceOver.rect.height, 1, accuracy: 1e-6)
        XCTAssertEqual(voiceOver.rect.origin.x, 200, accuracy: 1e-6)
        XCTAssertEqual(voiceOver.rect.origin.y, CommentFloorMetrics.mainAvatarSize, accuracy: 1e-6)
        XCTAssertEqual(voiceOver.arrowEdge, .top)

        // 6. 零尺寸与非有限坐标输入不会产出 NaN 或负尺寸。
        let invalid = CommentFloorPopoverAnchor.resolve(
            pressLocation: CGPoint(x: CGFloat.nan, y: CGFloat.infinity),
            pressYInViewport: CGFloat.nan,
            floorSize: .zero,
            viewportHeight: 0
        )
        XCTAssertTrue(invalid.rect.origin.x.isFinite)
        XCTAssertTrue(invalid.rect.origin.y.isFinite)
        XCTAssertGreaterThan(invalid.rect.width, 0)
        XCTAssertGreaterThan(invalid.rect.height, 0)
        XCTAssertTrue(invalid.arrowEdge == .top || invalid.arrowEdge == .bottom)
    }

    // MARK: - 10. 右侧系统滚动条长按快拖避让与 UIScrollView 滚动/指示条手势严格互斥

    func testRightEdgeScrollbarGrabZoneAndScrollIndicatorRejectionAllowsCenterAndRespectsSafeAreaAndRTL() {
        let baseVerticalScroll = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 18_400, width: 440, height: 956),
            contentSize: CGSize(width: 440, height: 64_000),
            touchLocationInScrollView: CGPoint(x: 200, y: 18_920)
        )

        // 1. 正常中部与左侧坐标允许触发楼层长按贴贴浮层（含刚好在右侧 28pt 保护带之外 x = 411.5）。
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [baseVerticalScroll]
            )
        )

        let leftSide = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 18_400, width: 440, height: 956),
            contentSize: CGSize(width: 440, height: 64_000),
            touchLocationInScrollView: CGPoint(x: 24, y: 18_600)
        )
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [leftSide]
            )
        )

        let justOutsideGrabZone = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 18_400, width: 440, height: 956),
            contentSize: CGSize(width: 440, height: 64_000),
            touchLocationInScrollView: CGPoint(x: 411.5, y: 18_920)
        )
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [justOutsideGrabZone]
            )
        )

        // 2. 视频 1 场景：触点落入右侧系统滚动条抓手保护带（440 - 28 = 412...440）直接拒绝长按。
        for rightX: CGFloat in [412.0, 424.0, 434.0, 439.5] {
            let rightEdgeTouch = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
                bounds: CGRect(x: 0, y: 18_400, width: 440, height: 956),
                contentSize: CGSize(width: 440, height: 64_000),
                touchLocationInScrollView: CGPoint(x: rightX, y: 18_920)
            )
            XCTAssertFalse(
                ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                    touchHitScrollIndicator: false,
                    containers: [rightEdgeTouch]
                ),
                "Expected right-edge scrollbar touch x=\(rightX) to be rejected"
            )
        }

        // 3. 命中 _UIScrollViewScrollIndicator 视图子树或可见纵向滚动条扩展热区时直接拒绝。
        XCTAssertTrue(ChogumiScrollSafeLongPressPolicy.isScrollIndicatorClassName("_UIScrollViewScrollIndicator"))
        XCTAssertFalse(ChogumiScrollSafeLongPressPolicy.isScrollIndicatorClassName("UIView"))
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: true,
                containers: [baseVerticalScroll]
            )
        )

        let customInsetIndicator = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 500, width: 440, height: 956),
            contentSize: CGSize(width: 440, height: 10_000),
            visibleVerticalIndicatorFrames: [CGRect(x: 392, y: 680, width: 8, height: 52)],
            touchLocationInScrollView: CGPoint(x: 380, y: 700)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [customInsetIndicator]
            )
        )

        // 4. 横屏右侧安全区（safeAreaRight = 62）与 RTL 左侧滚动条保护带同样精确避让。
        let landscapeRightSafeInset = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 0, width: 956, height: 440),
            contentSize: CGSize(width: 956, height: 12_000),
            safeAreaRight: 62,
            touchLocationInScrollView: CGPoint(x: 870, y: 200) // safeRight = 894, grab zone = [866, 956]
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [landscapeRightSafeInset]
            )
        )

        let rtlLeadingScrollbar = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 0, width: 393, height: 852),
            contentSize: CGSize(width: 393, height: 8_000),
            isRightToLeft: true,
            touchLocationInScrollView: CGPoint(x: 18, y: 400)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [rtlLeadingScrollbar]
            )
        )

        // 5. 子视图拦截器（贴贴芯片 / 贴贴投票项 ChogumiLongPressInterceptingTouchView）照常隔离父楼层长按。
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                touchInterceptedByChild: true,
                containers: [baseVerticalScroll]
            )
        )
    }

    func testActiveScrollKnobScrubberPanAndContentOffsetDriftRejectAndExcludeSimultaneousLongPress() {
        // 1. UIScrollViewKnobLongPressGestureRecognizer（0.1s 激活系统滚动条快拖）与 UIPanGestureRecognizer 严禁与楼层长按同时识别。
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.isScrollDrivingGestureClassName(
                "UIScrollViewKnobLongPressGestureRecognizer"
            )
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
                otherIsPanOrPinch: false,
                otherGestureClassName: "UIScrollViewKnobLongPressGestureRecognizer"
            )
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
                otherIsPanOrPinch: true,
                otherGestureClassName: "UIScrollViewPanGestureRecognizer"
            )
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
                otherIsPanOrPinch: false,
                otherGestureClassName: "_UIPointerInteractionPressGestureRecognizer",
                otherViewClassName: "_UIScrollViewScrollIndicator"
            )
        )

        // 2. UIScrollViewDelayedTouchesBeganGestureRecognizer（0.15s 静止触摸延迟释放）与普通点按识别器必须允许共存，确保楼层中部静止长按 100% 正常弹出。
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.isScrollDrivingGestureClassName(
                "UIScrollViewDelayedTouchesBeganGestureRecognizer"
            )
        )
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
                otherIsPanOrPinch: false,
                otherGestureClassName: "UIScrollViewDelayedTouchesBeganGestureRecognizer"
            )
        )
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
                otherIsPanOrPinch: false,
                otherGestureClassName: "UITapGestureRecognizer"
            )
        )

        // 3. 外层 UIScrollView 处于 isDragging / isDecelerating / 指示条快拖激活或按住期间 contentOffset 已滚动 > 2pt 时一律拒绝。
        let dragging = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 1200, width: 393, height: 852),
            contentSize: CGSize(width: 393, height: 9000),
            isDragging: true,
            touchLocationInScrollView: CGPoint(x: 180, y: 1500)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [dragging]
            )
        )

        let decelerating = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 1200, width: 393, height: 852),
            contentSize: CGSize(width: 393, height: 9000),
            isDecelerating: true,
            touchLocationInScrollView: CGPoint(x: 180, y: 1500)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [decelerating]
            )
        )

        let knobActive = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 1200, width: 393, height: 852),
            contentSize: CGSize(width: 393, height: 9000),
            hasActiveScrollGesture: true,
            touchLocationInScrollView: CGPoint(x: 180, y: 1500)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [knobActive]
            )
        )

        // 视频 1 关键边界：手指在超长帖仅微移 < 10pt，但滚动条快拖已令 contentOffset 滚动数百 pt -> 立即判定滚动中并拒绝！
        let scrubbedOffsetDrift = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 17_800, width: 440, height: 956),
            contentSize: CGSize(width: 440, height: 64_000),
            touchLocationInScrollView: CGPoint(x: 200, y: 18_200),
            initialContentOffset: CGPoint(x: 0, y: 18_400),
            currentContentOffset: CGPoint(x: 0, y: 17_800)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [scrubbedOffsetDrift]
            )
        )

        // 静止按压零偏移或亚像素抖动（<= 2pt）正常放行。
        let stationary = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 18_400, width: 440, height: 956),
            contentSize: CGSize(width: 440, height: 64_000),
            touchLocationInScrollView: CGPoint(x: 200, y: 18_800),
            initialContentOffset: CGPoint(x: 0, y: 18_400),
            currentContentOffset: CGPoint(x: 0, y: 18_400.5)
        )
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [stationary]
            )
        )
    }

    func testNestedHorizontalInsideVerticalScrollViewUsesOuterVerticalScrollbarAndBothScrollStates() {
        // 内层横向章节滑轨（如 SubjectLuminousEpisodesRailView：contentSize.width > bounds.width，无纵向滚动条）：
        // 触点虽在内层滑轨右端（x = 385，但在外层纵向视口居中 x = 190），不应被内层误判为纵向滚动条区域！
        let innerHorizontalRail = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 200, y: 0, width: 393, height: 96),
            contentSize: CGSize(width: 2400, height: 96),
            alwaysBounceVertical: false,
            showsVerticalScrollIndicator: false,
            touchLocationInScrollView: CGPoint(x: 585, y: 48),
            initialContentOffset: CGPoint(x: 200, y: 0),
            currentContentOffset: CGPoint(x: 200, y: 0)
        )
        let outerVerticalPageCenter = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 420, width: 393, height: 852),
            contentSize: CGSize(width: 393, height: 3200),
            alwaysBounceVertical: true,
            showsVerticalScrollIndicator: true,
            touchLocationInScrollView: CGPoint(x: 190, y: 760),
            initialContentOffset: CGPoint(x: 0, y: 420),
            currentContentOffset: CGPoint(x: 0, y: 420)
        )
        XCTAssertFalse(ChogumiScrollSafeLongPressPolicy.isVerticallyScrollable(innerHorizontalRail))
        XCTAssertTrue(ChogumiScrollSafeLongPressPolicy.isVerticallyScrollable(outerVerticalPageCenter))
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [innerHorizontalRail, outerVerticalPageCenter]
            )
        )

        // 当触点落入外层纵向页面的右侧 28pt 滚动条热区（x = 380 >= 393 - 28 = 365）时，外层快照拦截拒绝。
        let outerVerticalRightEdge = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 0, y: 420, width: 393, height: 852),
            contentSize: CGSize(width: 393, height: 3200),
            alwaysBounceVertical: true,
            showsVerticalScrollIndicator: true,
            touchLocationInScrollView: CGPoint(x: 380, y: 760)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [innerHorizontalRail, outerVerticalRightEdge]
            )
        )

        // 当内层横向滑轨正在横向滚动（currentContentOffset.x 偏移 18pt）时，同样禁止触发长按进单集讨论。
        let innerScrollingHorizontally = ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
            bounds: CGRect(x: 218, y: 0, width: 393, height: 96),
            contentSize: CGSize(width: 2400, height: 96),
            alwaysBounceVertical: false,
            showsVerticalScrollIndicator: false,
            touchLocationInScrollView: CGPoint(x: 400, y: 48),
            initialContentOffset: CGPoint(x: 200, y: 0),
            currentContentOffset: CGPoint(x: 218, y: 0)
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: [innerScrollingHorizontally, outerVerticalPageCenter]
            )
        )
    }

    func testPostLongPressTapSuppressionCooldownExpiresMonotonically() {
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                lastLongPressNanos: 0,
                nowNanos: 1_000_000_000
            )
        )
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                lastLongPressNanos: 1_000_000_000,
                nowNanos: 1_200_000_000
            )
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                lastLongPressNanos: 1_000_000_000,
                nowNanos: 1_600_000_000
            )
        )
    }

    #if canImport(UIKit)
    @MainActor
    func testUIKitScrollSafeInspectorWithRealUIScrollViewKnobAndDelayedTouchRecognizers() {
        let scrollView = UIScrollView(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        scrollView.contentSize = CGSize(width: 440, height: 48_000)
        scrollView.showsVerticalScrollIndicator = true
        scrollView.contentOffset = CGPoint(x: 0, y: 12_000)
        scrollView.layoutIfNeeded()
        scrollView.flashScrollIndicators()
        scrollView.layoutIfNeeded()

        let floorView = UIView(frame: CGRect(x: 0, y: 12_100, width: 440, height: 180))
        scrollView.addSubview(floorView)

        let guarded = ChogumiScrollGuardedLongPressRecognizer(target: nil, action: nil)
        floorView.addGestureRecognizer(guarded)
        guarded.captureInitialScrollOffsets(from: floorView)
        XCTAssertEqual(guarded.initialOffset(for: scrollView), CGPoint(x: 0, y: 12_000))

        // 1. 静止态：无活跃滚动手势，中部允许开始长按；右侧滚动条保护带拒绝。
        XCTAssertFalse(ChogumiScrollSafeLongPressInspector.hasActivelyScrollingAncestor(for: guarded))
        let centerSnapshots = ChogumiScrollSafeLongPressInspector.ancestorScrollSnapshots(
            from: floorView,
            locationProvider: { _ in CGPoint(x: 200, y: 12_160) },
            initialOffsetProvider: { guarded.initialOffset(for: $0) }
        )
        XCTAssertEqual(centerSnapshots.count, 1)
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: centerSnapshots
            )
        )

        let rightEdgeSnapshots = ChogumiScrollSafeLongPressInspector.ancestorScrollSnapshots(
            from: floorView,
            locationProvider: { _ in CGPoint(x: 432, y: 12_160) },
            initialOffsetProvider: { guarded.initialOffset(for: $0) }
        )
        XCTAssertFalse(
            ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
                touchHitScrollIndicator: false,
                containers: rightEdgeSnapshots
            )
        )

        // 2. 核对真实 UIScrollView 内置手势共存关系：
        //    - UIScrollViewPanGestureRecognizer 与 UIScrollViewKnobLongPressGestureRecognizer 必须互斥（false）；
        //    - UIScrollViewDelayedTouchesBeganGestureRecognizer 必须允许共存（true）。
        let scrollRecognizers = scrollView.gestureRecognizers ?? []
        XCTAssertFalse(
            ChogumiScrollSafeLongPressInspector.shouldRecognizeSimultaneously(
                guarded,
                with: scrollView.panGestureRecognizer
            )
        )
        let knobRecognizers = scrollRecognizers.filter {
            NSStringFromClass(type(of: $0)).contains("Knob")
        }
        XCTAssertFalse(knobRecognizers.isEmpty)
        for knob in knobRecognizers {
            XCTAssertFalse(
                ChogumiScrollSafeLongPressInspector.shouldRecognizeSimultaneously(
                    guarded,
                    with: knob
                )
            )
        }
        let delayedBeganRecognizers = scrollRecognizers.filter {
            NSStringFromClass(type(of: $0)).contains("DelayedTouchesBegan")
        }
        for delayed in delayedBeganRecognizers {
            XCTAssertTrue(
                ChogumiScrollSafeLongPressInspector.shouldRecognizeSimultaneously(
                    guarded,
                    with: delayed
                )
            )
        }

        // 3. 滚动条快拖令 contentOffset 漂移后，立即判定外层处于活跃滚动中并拒绝/取消长按。
        scrollView.contentOffset = CGPoint(x: 0, y: 11_640)
        XCTAssertTrue(ChogumiScrollSafeLongPressInspector.hasActivelyScrollingAncestor(for: guarded))
        XCTAssertFalse(ChogumiScrollSafeLongPressInspector.shouldBegin(guarded))

        var cancelCallbackCount = 0
        guarded.onScrollCancelled = {
            cancelCallbackCount += 1
        }
        guarded.cancelOrFailForActiveScroll()
        XCTAssertEqual(cancelCallbackCount, 1)

        // 4. ChogumiLongPressInterceptingTouchView 同样与 UIScrollView 滚动/快拖互斥、内部点按与长按互斥，
        //    且严禁与父楼层点击识别器同时识别，同时要求父楼层点击等待贴贴手势失败，并在禁用态继续保持吸点。
        let reactionOverlay = ChogumiLongPressInterceptingTouchView(
            frame: CGRect(x: 16, y: 120, width: 64, height: 28)
        )
        floorView.addSubview(reactionOverlay)
        let parentTap = UITapGestureRecognizer(target: nil, action: nil)
        floorView.addGestureRecognizer(parentTap)

        let internalRecognizers = reactionOverlay.gestureRecognizers ?? []
        XCTAssertEqual(internalRecognizers.count, 2)
        let tapRecognizer = internalRecognizers.first { $0 is UITapGestureRecognizer }
        let longPressRecognizer = internalRecognizers.first { $0 is ChogumiScrollGuardedLongPressRecognizer }
        XCTAssertNotNil(tapRecognizer)
        XCTAssertNotNil(longPressRecognizer)
        if let tapRecognizer {
            XCTAssertTrue(tapRecognizer.isEnabled, "absorbsTapWhenDisabled defaults true so mutating chips never leak taps")
            XCTAssertFalse(
                reactionOverlay.gestureRecognizer(
                    tapRecognizer,
                    shouldRecognizeSimultaneouslyWith: parentTap
                )
            )
            XCTAssertTrue(
                reactionOverlay.gestureRecognizer(
                    tapRecognizer,
                    shouldBeRequiredToFailBy: parentTap
                )
            )
            XCTAssertFalse(
                reactionOverlay.gestureRecognizer(
                    tapRecognizer,
                    shouldBeRequiredToFailBy: scrollView.panGestureRecognizer
                )
            )
        }
        if let longPressRecognizer {
            reactionOverlay.onLongPress = {}
            XCTAssertFalse(
                reactionOverlay.gestureRecognizer(
                    longPressRecognizer,
                    shouldRecognizeSimultaneouslyWith: parentTap
                )
            )
            XCTAssertTrue(
                reactionOverlay.gestureRecognizer(
                    longPressRecognizer,
                    shouldBeRequiredToFailBy: parentTap
                )
            )
            XCTAssertFalse(
                reactionOverlay.gestureRecognizer(
                    longPressRecognizer,
                    shouldBeRequiredToFailBy: scrollView.panGestureRecognizer
                )
            )
            for delayed in delayedBeganRecognizers {
                XCTAssertTrue(
                    reactionOverlay.gestureRecognizer(
                        longPressRecognizer,
                        shouldRecognizeSimultaneouslyWith: delayed
                    )
                )
                XCTAssertFalse(
                    reactionOverlay.gestureRecognizer(
                        longPressRecognizer,
                        shouldBeRequiredToFailBy: delayed
                    )
                )
            }
        }
        for r in internalRecognizers {
            XCTAssertFalse(
                reactionOverlay.gestureRecognizer(
                    r,
                    shouldRecognizeSimultaneouslyWith: scrollView.panGestureRecognizer
                )
            )
            for knob in knobRecognizers {
                XCTAssertFalse(
                    reactionOverlay.gestureRecognizer(
                        r,
                        shouldRecognizeSimultaneouslyWith: knob
                    )
                )
            }
        }
        XCTAssertFalse(
            reactionOverlay.gestureRecognizer(
                internalRecognizers[0],
                shouldRecognizeSimultaneouslyWith: internalRecognizers[1]
            )
        )
    }
    #endif

    // MARK: - 14. 贴贴芯片与投票选项防穿透（手势互斥、失败依赖与楼层级 ChogumiFloorTouchGate）

    func testReactionOverlaySimultaneityAndFailureRequirementPreventFloorTapThrough() {
        // 1. 贴贴短按（isLongPress: false）严禁与任何外层识别器同时识别（含父楼层点击、SwiftUI 宿主手势与延迟触摸）。
        for otherClass in [
            "UITapGestureRecognizer",
            "SwiftUIGestureRecognizer",
            "_UIHostingViewGestureRecognizer",
            "UIKitGestureRecognizer",
            "UIScrollViewDelayedTouchesBeganGestureRecognizer",
            "UIScrollViewPanGestureRecognizer",
        ] {
            XCTAssertFalse(
                ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRecognizeSimultaneously(
                    isLongPress: false,
                    otherIsPanOrPinch: otherClass.contains("Pan"),
                    otherGestureClassName: otherClass
                ),
                "Reaction tap must never recognize simultaneously with \(otherClass)"
            )
        }

        // 2. 贴贴长按（isLongPress: true）仅允许与 UIScrollViewDelayedTouchesBeganGestureRecognizer 共存，
        //    严禁与父楼层点击、SwiftUI 宿主手势、拖拽或滚动条快拖共存。
        XCTAssertTrue(
            ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRecognizeSimultaneously(
                isLongPress: true,
                otherIsPanOrPinch: false,
                otherGestureClassName: "UIScrollViewDelayedTouchesBeganGestureRecognizer"
            )
        )
        for blockedForLongPress in [
            ("UITapGestureRecognizer", false),
            ("SwiftUIGestureRecognizer", false),
            ("UIKitGestureRecognizer", false),
            ("UIScrollViewPanGestureRecognizer", true),
            ("UIScrollViewKnobLongPressGestureRecognizer", false),
        ] {
            XCTAssertFalse(
                ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRecognizeSimultaneously(
                    isLongPress: true,
                    otherIsPanOrPinch: blockedForLongPress.1,
                    otherGestureClassName: blockedForLongPress.0
                ),
                "Reaction long-press must not recognize simultaneously with \(blockedForLongPress.0)"
            )
        }

        // 3. 失败依赖：外层非滚动点击/宿主识别器须等待贴贴手势失败，滚动/缩放/滚条/延迟触摸绝不等待。
        for mustWait in ["UITapGestureRecognizer", "SwiftUIGestureRecognizer", "UIKitGestureRecognizer"] {
            XCTAssertTrue(
                ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRequireFailure(
                    otherIsPanOrPinch: false,
                    otherGestureClassName: mustWait
                ),
                "Expected \(mustWait) to wait for reaction overlay failure"
            )
        }
        for mustNotWait in [
            ("UIScrollViewPanGestureRecognizer", true, nil),
            ("UIPinchGestureRecognizer", true, nil),
            ("UIScrollViewKnobLongPressGestureRecognizer", false, nil),
            ("UIScrollViewDelayedTouchesBeganGestureRecognizer", false, nil),
            ("_UIPointerInteractionPressGestureRecognizer", false, "_UIScrollViewScrollIndicator"),
        ] as [(String, Bool, String?)] {
            XCTAssertFalse(
                ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRequireFailure(
                    otherIsPanOrPinch: mustNotWait.1,
                    otherGestureClassName: mustNotWait.0,
                    otherViewClassName: mustNotWait.2
                ),
                "Expected scroll gesture \(mustNotWait.0) not to wait on reaction overlay"
            )
        }
    }

    @MainActor
    func testFloorTouchGateSuppressesQuickTapSlowHoldLongPressAndReleasesOnDetach() {
        let gate = ChogumiFloorTouchGate()
        let t0: UInt64 = 10_000_000_000

        // 初始状态允许正常点击楼层回复。
        XCTAssertFalse(gate.shouldSuppressFloorTap(nowNanos: t0))

        // 1. UIScrollView delaysContentTouches 场景：快点 60ms 尚未进入 touchesBegan，仅触发 shouldReceive 即可拦住穿透。
        gate.recordChildTouchReceived(nowNanos: t0)
        XCTAssertTrue(gate.shouldSuppressFloorTap(nowNanos: t0 + 60_000_000))
        XCTAssertFalse(
            gate.shouldSuppressFloorTap(
                nowNanos: t0 + ChogumiScrollSafeLongPressPolicy.postChildTapCooldownNanos
            )
        )

        // 2. 较慢短按（420ms）：按住期间 activeTouchIDs 持续拦截，松手后冷却窗口内继续拦截，过期后恢复。
        let touchToken = NSObject()
        let touchID = ObjectIdentifier(touchToken)
        let slowStart = t0 + 1_000_000_000
        gate.beginChildTouch(id: touchID, nowNanos: slowStart)
        XCTAssertTrue(gate.hasActiveChildTouch)
        XCTAssertTrue(gate.shouldSuppressFloorTap(nowNanos: slowStart + 420_000_000))

        let releaseTime = slowStart + 420_000_000
        gate.endChildTouch(id: touchID, nowNanos: releaseTime)
        gate.recordChildTapFired(nowNanos: releaseTime)
        XCTAssertFalse(gate.hasActiveChildTouch)
        XCTAssertTrue(gate.shouldSuppressFloorTap(nowNanos: releaseTime + 10_000_000))
        XCTAssertFalse(
            gate.shouldSuppressFloorTap(
                nowNanos: releaseTime + ChogumiScrollSafeLongPressPolicy.postChildTapCooldownNanos
            )
        )

        // 3. 长按贴贴看名单：松手后复用 500ms 冷却窗阻止误弹回复框。
        let lpTime = releaseTime + 2_000_000_000
        gate.recordChildLongPress(nowNanos: lpTime)
        XCTAssertTrue(gate.shouldSuppressFloorTap(nowNanos: lpTime + 350_000_000))
        XCTAssertFalse(
            gate.shouldSuppressFloorTap(
                nowNanos: lpTime + ChogumiScrollSafeLongPressPolicy.postLongPressTapCooldownNanos
            )
        )

        // 4. 视图中途卸载（cancelChildTouches）：清理残留触点，楼层回复绝不会被永久锁死。
        let detachedToken = NSObject()
        let detachedID = ObjectIdentifier(detachedToken)
        let detachStart = lpTime + 2_000_000_000
        gate.beginChildTouch(id: detachedID, nowNanos: detachStart)
        XCTAssertTrue(gate.hasActiveChildTouch)
        gate.cancelChildTouches(ids: [detachedID])
        XCTAssertFalse(gate.hasActiveChildTouch)
        XCTAssertFalse(
            gate.shouldSuppressFloorTap(
                nowNanos: detachStart + ChogumiScrollSafeLongPressPolicy.postChildTapCooldownNanos
            )
        )

        // 5. 贴贴芯片命中扩展量恰好为间距一半，消除芯片间死区且零重叠。
        XCTAssertEqual(
            CommentFloorMetrics.reactionChipHitExpansion * 2,
            CommentFloorMetrics.reactionChipSpacing
        )
    }

    // MARK: - 13. 楼层绝交二次确认按精确楼层锚点隔离（同用户多楼层仅触发被长按的那一层）

    func testModerationBlockConfirmScopesAnchorToPressedFloorOnly() {
        let action = CommentFloorModerationAction.block(
            username: "frieren",
            displayName: "芙莉莲",
            sourceAnchorID: "topic-group-41001#50002"
        )
        if case let .block(username, displayName, sourceAnchorID) = action {
            XCTAssertEqual(username, "frieren")
            XCTAssertEqual(displayName, "芙莉莲")
            XCTAssertEqual(sourceAnchorID, "topic-group-41001#50002")
        } else {
            XCTFail("Expected .block moderation action")
        }

        let scoped = ModerationBlockConfirm(
            username: "frieren",
            displayName: "芙莉莲",
            sourceAnchorID: "topic-group-41001#50002"
        )
        XCTAssertEqual(scoped.dialogTitle, "与「芙莉莲」绝交？")
        XCTAssertTrue(scoped.matchesAnchor("topic-group-41001#50002"))
        XCTAssertFalse(scoped.matchesAnchor("topic-group-41001#50099"))

        let legacyUnscoped = ModerationBlockConfirm(username: "frieren", displayName: "芙莉莲")
        XCTAssertNil(legacyUnscoped.sourceAnchorID)
        XCTAssertFalse(legacyUnscoped.matchesAnchor("topic-group-41001#50002"))
    }
}
