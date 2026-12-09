import ChogumiModel
import ChogumiUI
import SwiftUI
import XCTest

final class ReaderPresentationTests: XCTestCase {
    // MARK: - 折叠式回复拇指坞状态机

    func testReplyComposerDefaultsCollapsedAndPreservesDraftAcrossCollapse() {
        var state = ReaderReplyComposerState()
        XCTAssertFalse(state.isExpanded)
        XCTAssertFalse(state.canSubmit)
        XCTAssertFalse(state.hasUnsentDraft)

        let target = ReaderReplyTarget(
            postId: 202,
            replyToId: 200,
            floorLabel: "#2",
            authorName: "北方藏书馆",
            rawQuoteContent: "第一遍看还没注意到配乐伏笔。"
        )
        XCTAssertEqual(target.bannerText, "回复 #2 北方藏书馆")
        XCTAssertFalse(target.bannerText.contains("·"))

        state.expand(for: target)
        XCTAssertTrue(state.isExpanded)
        XCTAssertEqual(state.replyTarget, target)

        state.text = "非常有同感"
        XCTAssertTrue(state.canSubmit)
        XCTAssertTrue(state.hasUnsentDraft)

        state.collapse()
        XCTAssertFalse(state.isExpanded)
        XCTAssertEqual(state.text, "非常有同感")
        XCTAssertEqual(state.replyTarget, target)

        state.appendMaskSnippet()
        XCTAssertEqual(state.text, "非常有同感 [mask]剧透内容[/mask]")

        state.isSending = true
        XCTAssertFalse(state.canSubmit)

        state.resetAfterSubmit()
        XCTAssertFalse(state.isExpanded)
        XCTAssertNil(state.replyTarget)
        XCTAssertEqual(state.text, "")
        XCTAssertFalse(state.isSending)
    }

    func testAppendMaskSnippetAvoidsDuplicateLeadingSpace() {
        var emptyState = ReaderReplyComposerState()
        emptyState.appendMaskSnippet()
        XCTAssertEqual(emptyState.text, "[mask]剧透内容[/mask]")

        var newlineState = ReaderReplyComposerState(text: "前文\n")
        newlineState.appendMaskSnippet()
        XCTAssertEqual(newlineState.text, "前文\n[mask]剧透内容[/mask]")
    }

    func testDraftPersistenceGatePreventsDeletingUnrestoredDraftOnRapidTargetSwitch() {
        var gate = ReaderDraftPersistenceGate()
        XCTAssertFalse(gate.canPersistCurrent)

        // 首次切到楼层 A 前尚未完成主回复草稿恢复：不得把空白占位写回覆盖既有草稿
        XCTAssertFalse(gate.beginTargetTransition())
        XCTAssertFalse(gate.canPersistCurrent)

        // 楼层 A 草稿尚未异步恢复就快速切到楼层 B：同样不得写回空白删除楼层 A 草稿
        XCTAssertFalse(gate.beginTargetTransition())
        XCTAssertFalse(gate.canPersistCurrent)

        // 楼层 B 恢复完成后，切往楼层 C 才允许落盘楼层 B，同时把楼层 C 置为待恢复
        gate.markRestored()
        XCTAssertTrue(gate.canPersistCurrent)
        XCTAssertTrue(gate.beginTargetTransition())
        XCTAssertFalse(gate.canPersistCurrent)

        // 在楼层 C 恢复前用户直接输入，立即开放落盘权限
        gate.markUserEdited()
        XCTAssertTrue(gate.canPersistCurrent)
        XCTAssertTrue(gate.beginTargetTransition())
        XCTAssertFalse(gate.canPersistCurrent)

        // 会话切换或提交清空后重置回待恢复态
        gate.markUserEdited()
        gate.reset()
        XCTAssertFalse(gate.canPersistCurrent)
    }

    // MARK: - 引用双向穿梭状态

    func testQuoteJumpReturnStateTracksOriginAndClearsOnConsume() {
        var shuttle = QuoteJumpReturnState()
        XCTAssertNil(shuttle.returnPillTitle)

        shuttle.jump(from: 905, originFloorLabel: "#5", to: 901)
        XCTAssertEqual(shuttle.highlightedPostId, 901)
        XCTAssertEqual(shuttle.returnPostId, 905)
        XCTAssertEqual(shuttle.returnPillTitle, "返回 #5")

        let returnedId = shuttle.consumeReturn()
        XCTAssertEqual(returnedId, 905)
        XCTAssertEqual(shuttle.highlightedPostId, 905)
        XCTAssertNil(shuttle.returnPostId)
        XCTAssertNil(shuttle.returnPillTitle)

        shuttle.jump(from: 905, originFloorLabel: "#5", to: 905)
        XCTAssertNil(shuttle.returnPostId)

        shuttle.focusDeepLink(postId: 909)
        XCTAssertEqual(shuttle.highlightedPostId, 909)
        XCTAssertNil(shuttle.returnPostId)
    }

    // MARK: - 日志长评进度、阅读时长与字号循环

    func testBlogReadingProgressClampsAndHandlesShortOrInvalidGeometry() {
        XCTAssertEqual(
            BlogReadingPresentation.readingProgress(scrollOffsetY: 0, contentHeight: 600, viewportHeight: 800),
            0
        )
        XCTAssertEqual(
            BlogReadingPresentation.readingProgress(scrollOffsetY: -40, contentHeight: 2000, viewportHeight: 800),
            0
        )
        XCTAssertEqual(
            BlogReadingPresentation.readingProgress(scrollOffsetY: 600, contentHeight: 2000, viewportHeight: 800),
            0.5,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            BlogReadingPresentation.readingProgress(scrollOffsetY: 1800, contentHeight: 2000, viewportHeight: 800),
            1.0
        )
        XCTAssertEqual(
            BlogReadingPresentation.readingProgress(scrollOffsetY: .nan, contentHeight: 2000, viewportHeight: 800),
            0
        )
    }

    func testBlogTextSizeCycleAndReadingMinutes() {
        XCTAssertEqual(BlogReadingPresentation.nextTextSize(after: .small), .standard)
        XCTAssertEqual(BlogReadingPresentation.nextTextSize(after: .standard), .large)
        XCTAssertEqual(BlogReadingPresentation.nextTextSize(after: .large), .small)

        XCTAssertEqual(BlogReadingPresentation.compactTextSizeBadge(for: .small), "小")
        XCTAssertEqual(BlogReadingPresentation.compactTextSizeBadge(for: .standard), "标")
        XCTAssertEqual(BlogReadingPresentation.compactTextSizeBadge(for: .large), "大")

        XCTAssertEqual(BlogReadingPresentation.estimatedReadingMinutes(for: ""), 1)
        let longArticle = "[b]" + String(repeating: "文", count: 720) + "[/b]"
        XCTAssertEqual(BlogReadingPresentation.estimatedReadingMinutes(for: longArticle), 3)

        let parts = BlogReadingPresentation.headerMetaParts(
            createdAtMillis: 1_700_000_000_000,
            rawContent: longArticle,
            nowMillis: 1_700_003_600_000
        )
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts.last, "阅读约 3 分钟")
        XCTAssertTrue(parts.allSatisfy { !$0.contains("·") })
    }

    // MARK: - 目录 7 类形态、单/多分类显隐、排序门控与路由投影

    func testIndexEntryPictureModeCoversAllSevenCategories() {
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .subject), .poster)
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .character), .avatar)
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .person), .avatar)
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .episode), .none)
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .blog), .none)
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .groupTopic), .none)
        XCTAssertEqual(IndexDetailsPresentation.pictureMode(for: .subjectTopic), .none)
    }

    func testIndexCategoryTabsAndSubtypePartsAutoHideWhenSingle() {
        let singleCategory = IndexDetailsBo(
            id: 1,
            title: "单分类动画目录",
            total: 10,
            typeCounts: [SubjectTypeCount(type: .anime, count: 10)],
            categoryCounts: [
                IndexCategoryCount(category: .subject, count: 10),
                IndexCategoryCount(category: .character, count: 0),
            ]
        )
        XCTAssertFalse(IndexDetailsPresentation.shouldShowCategoryTabs(for: singleCategory))
        XCTAssertEqual(IndexDetailsPresentation.subjectSubtypeParts(from: singleCategory), [])

        let mixedCategory = IndexDetailsBo(
            id: 2,
            title: "混合策展目录",
            total: 12,
            typeCounts: [
                SubjectTypeCount(type: .anime, count: 6),
                SubjectTypeCount(type: .book, count: 3),
            ],
            categoryCounts: [
                IndexCategoryCount(category: .subject, count: 9),
                IndexCategoryCount(category: .episode, count: 3),
            ]
        )
        XCTAssertTrue(IndexDetailsPresentation.shouldShowCategoryTabs(for: mixedCategory))
        XCTAssertEqual(IndexDetailsPresentation.subjectSubtypeParts(from: mixedCategory), ["动画 6", "书籍 3"])
    }

    func testIndexReconciledCategorySwitchesToRemainingCategoryWhenActiveBecomesEmpty() {
        let twoCategories = IndexDetailsBo(
            id: 21,
            title: "双分类目录",
            total: 4,
            categoryCounts: [
                IndexCategoryCount(category: .subject, count: 3),
                IndexCategoryCount(category: .character, count: 1),
            ]
        )
        XCTAssertEqual(
            IndexDetailsPresentation.reconciledCategory(current: .character, details: twoCategories),
            .character
        )

        // 删除当前已选分类（角色）的最后一条后，分类栏收起且必须自动切回仅存的非空分类（作品）
        let onlySubjectsLeft = IndexDetailsBo(
            id: 21,
            title: "双分类目录",
            total: 3,
            categoryCounts: [
                IndexCategoryCount(category: .subject, count: 3),
                IndexCategoryCount(category: .character, count: 0),
            ]
        )
        XCTAssertFalse(IndexDetailsPresentation.shouldShowCategoryTabs(for: onlySubjectsLeft))
        XCTAssertEqual(
            IndexDetailsPresentation.reconciledCategory(current: .character, details: onlySubjectsLeft),
            .subject
        )

        // 整个目录全空时保留原分类以呈现空态
        let completelyEmpty = IndexDetailsBo(
            id: 21,
            title: "空目录",
            total: 0,
            categoryCounts: [
                IndexCategoryCount(category: .subject, count: 0),
                IndexCategoryCount(category: .character, count: 0),
            ]
        )
        XCTAssertEqual(
            IndexDetailsPresentation.reconciledCategory(current: .character, details: completelyEmpty),
            .character
        )
    }

    func testIndexSortControlAndRatingTextRespectPublicRatingsFeature() {
        let ratingsOff = appFeatures(
            mode: .full,
            showPublicRatings: false,
            showCoverScores: false,
            showFriendMarks: false
        )
        let ratingsOn = appFeatures(
            mode: .full,
            showPublicRatings: true,
            showCoverScores: true,
            showFriendMarks: false
        )

        XCTAssertFalse(IndexDetailsPresentation.showsSortControl(pane: .entries, category: .subject, features: ratingsOff))
        XCTAssertTrue(IndexDetailsPresentation.showsSortControl(pane: .entries, category: .subject, features: ratingsOn))
        XCTAssertFalse(IndexDetailsPresentation.showsSortControl(pane: .entries, category: .character, features: ratingsOn))
        XCTAssertTrue(IndexDetailsPresentation.showsSortControl(pane: .comments, category: .character, features: ratingsOff))

        let subjectEntry = IndexEntryBo(id: 1, targetId: 531, category: .subject, name: "ARIA", ratingScore: 9.0)
        XCTAssertNil(IndexDetailsPresentation.ratingText(for: subjectEntry, features: ratingsOff))
        XCTAssertEqual(IndexDetailsPresentation.ratingText(for: subjectEntry, features: ratingsOn), "★ 9.0")
    }

    func testIndexReorderGateAndEntryMetadataAndRoutes() {
        let own = IndexDetailsBo(id: 10, title: "自建目录", isOwn: true)
        let other = IndexDetailsBo(id: 11, title: "他人目录", isOwn: false)

        XCTAssertTrue(IndexDetailsPresentation.canReorderEntries(details: own, sort: .order, hasMore: false, isLoading: false))
        XCTAssertFalse(IndexDetailsPresentation.canReorderEntries(details: own, sort: .rating, hasMore: false, isLoading: false))
        XCTAssertFalse(IndexDetailsPresentation.canReorderEntries(details: own, sort: .order, hasMore: true, isLoading: false))
        XCTAssertFalse(IndexDetailsPresentation.canReorderEntries(details: other, sort: .order, hasMore: false, isLoading: false))

        XCTAssertFalse(IndexDetailsPresentation.showsCollectControl(for: nil))
        XCTAssertFalse(IndexDetailsPresentation.showsCollectControl(for: own))
        XCTAssertFalse(
            IndexDetailsPresentation.showsCollectControl(
                for: IndexDetailsBo(id: 10, title: "自建误收藏目录", isCollected: true, isOwn: true)
            )
        )
        XCTAssertTrue(IndexDetailsPresentation.showsCollectControl(for: other))
        XCTAssertTrue(
            IndexDetailsPresentation.showsCollectControl(
                for: IndexDetailsBo(id: 11, title: "他人已收藏目录", isCollected: true, isOwn: false)
            )
        )

        let epEntry = IndexEntryBo(
            id: 2,
            targetId: 9012,
            category: .episode,
            name: "风之谷",
            parentName: "水星领航员",
            episodeSort: 9
        )
        let epMeta = IndexDetailsPresentation.entryMetadata(for: epEntry)
        XCTAssertEqual(epMeta.kindTag, "EP 9")
        XCTAssertEqual(epMeta.metaParts, ["水星领航员"])

        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 1, targetId: 10, category: .subject, name: "")), .subject(id: 10))
        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 2, targetId: 20, category: .character, name: "")), .mono(type: .character, id: 20))
        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 3, targetId: 30, category: .person, name: "")), .mono(type: .person, id: 30))
        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 4, targetId: 40, category: .episode, name: "")), .episode(id: 40, focusPostId: nil))
        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 5, targetId: 50, category: .blog, name: "")), .blog(id: 50, focusPostId: nil))
        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 6, targetId: 60, category: .groupTopic, name: "")), .topic(type: .group, id: 60, focusPostId: nil))
        XCTAssertEqual(IndexDetailsPresentation.route(for: IndexEntryBo(id: 7, targetId: 70, category: .subjectTopic, name: "")), .topic(type: .subject, id: 70, focusPostId: nil))

        XCTAssertEqual(IndexDetailsPresentation.rankLabel(for: 0), "01")
        XCTAssertEqual(IndexDetailsPresentation.rankLabel(for: 11), "12")
        XCTAssertFalse(IndexDetailsPresentation.shouldShowCollapsedTitle(scrollOffsetY: 60))
        XCTAssertTrue(IndexDetailsPresentation.shouldShowCollapsedTitle(scrollOffsetY: 120))
    }

    func testIndexTitleValidationEnforcesLimitAndBusyState() {
        let empty = IndexTitleValidation(rawTitle: "   ", maxLength: 40)
        XCTAssertFalse(empty.canSubmit)
        XCTAssertFalse(empty.isOverLimit)

        let valid = IndexTitleValidation(rawTitle: "  安静的日常  ", maxLength: 40)
        XCTAssertEqual(valid.count, 5)
        XCTAssertTrue(valid.canSubmit)

        let busy = IndexTitleValidation(rawTitle: "安静的日常", maxLength: 40, isBusy: true)
        XCTAssertFalse(busy.canSubmit)

        let over = IndexTitleValidation(rawTitle: String(repeating: "字", count: 41), maxLength: 40)
        XCTAssertTrue(over.isOverLimit)
        XCTAssertFalse(over.canSubmit)
    }

    func testBlogAndIndexSurfacesStrictlyForbidReactions() {
        XCTAssertEqual(reactionsOf(surface: .topic(type: .subject, topicId: 1)), commonReactions)
        XCTAssertEqual(reactionsOf(surface: .topic(type: .group, topicId: 2)), commonReactions)
        XCTAssertEqual(reactionsOf(surface: .blog(blogId: 3)), [])
        XCTAssertEqual(reactionsOf(surface: .index(indexId: 4)), [])
    }

    func testNavigationTitleTypographyMatchesInlineNavigationHeadlineConstant() {
        XCTAssertEqual(
            ChogumiTypography.navigationTitle,
            Font.system(.headline, design: .default, weight: .semibold)
        )
        XCTAssertGreaterThan(ReaderLayoutMetrics.blogReferenceDividerHeight, 0)
        XCTAssertGreaterThan(ReaderLayoutMetrics.parentPillPosterSize.height, ReaderLayoutMetrics.parentPillPosterSize.width)
    }
}
