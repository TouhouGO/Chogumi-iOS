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

    @MainActor
    func testReaderReplyComposerStoreTracksHasUnsentDraftIndependentlyAndResetsCleanly() {
        let store = ReaderReplyComposerStore()
        XCTAssertFalse(store.isExpanded)
        XCTAssertFalse(store.hasUnsentDraft)
        XCTAssertFalse(store.canSubmit)

        store.text = "   \n  "
        XCTAssertFalse(store.hasUnsentDraft)
        XCTAssertFalse(store.canSubmit)

        store.text = "你"
        XCTAssertTrue(store.hasUnsentDraft)
        XCTAssertTrue(store.canSubmit)

        store.text = "你好，测试连续打字"
        XCTAssertTrue(store.hasUnsentDraft)

        store.isExpanded = true
        store.isSending = true
        XCTAssertFalse(store.canSubmit)

        store.resetAfterSubmit()
        XCTAssertFalse(store.isExpanded)
        XCTAssertNil(store.replyTarget)
        XCTAssertEqual(store.text, "")
        XCTAssertFalse(store.hasUnsentDraft)
        XCTAssertFalse(store.isSending)
    }

    func testReaderFloorAnchorStateHandlesSubReplyTwoPhaseImageGrowthSettleAndUserCancel() {
        let opening = CommentThreadBo(
            anchor: CommentItemBo(
                id: 1001, mainId: 477_931, relatedId: 0,
                creatorId: 1, creatorNickname: "OP", creatorUsername: "op", creatorAvatar: nil,
                content: "主楼", createdAtMillis: 1, state: .normal
            )
        )
        let floor5Anchor = CommentItemBo(
            id: 5000, mainId: 477_931, relatedId: 0,
            creatorId: 2, creatorNickname: "U", creatorUsername: "u", creatorAvatar: nil,
            content: "#5 主楼", createdAtMillis: 2, state: .normal
        )
        let floor5Sub1 = CommentItemBo(
            id: 5001, mainId: 477_931, relatedId: 5000,
            creatorId: 1, creatorNickname: "OP", creatorUsername: "op", creatorAvatar: nil,
            content: "#5-1", createdAtMillis: 3, state: .normal
        )
        let floor5Sub5 = CommentItemBo(
            id: 5005, mainId: 477_931, relatedId: 5000,
            creatorId: 1, creatorNickname: "OP", creatorUsername: "op", creatorAvatar: nil,
            content: "#5-5", createdAtMillis: 4, state: .normal
        )

        let staleReading = FloorReading(
            threads: [opening, CommentThreadBo(anchor: floor5Anchor, replies: [floor5Sub1])],
            firstIsPost: true,
            blocked: BlockedUsers.none
        )
        let freshReading = FloorReading(
            threads: [opening, CommentThreadBo(anchor: floor5Anchor, replies: [floor5Sub1, floor5Sub5])],
            firstIsPost: true,
            blocked: BlockedUsers.none
        )

        var anchor = ReaderFloorAnchorState()
        let t0: UInt64 = 1_000_000_000

        // 缓存旧数据尚无 #5-5：不得提前消费 focusPostId
        XCTAssertNil(anchor.consumeInitialFocusIfNeeded(focusPostId: 5005, in: staleReading, nowNanos: t0))
        XCTAssertNil(anchor.consumedFocusPostId)

        // 网络补全 #5-5 后首次消费：楼中楼走两阶段定位（先主楼 5000 再子回复 5005）
        let started = anchor.consumeInitialFocusIfNeeded(focusPostId: 5005, in: freshReading, nowNanos: t0)
        XCTAssertEqual(started?.action, .twoPhaseScroll(anchorId: 5000, targetPostId: 5005))
        XCTAssertEqual(anchor.consumedFocusPostId, 5005)
        XCTAssertTrue(anchor.isScrollActionPending)

        // 同一 focusPostId 再次触发（例如关闭弹窗或页面重现）绝不重复跳楼
        XCTAssertNil(anchor.consumeInitialFocusIfNeeded(focusPostId: 5005, in: freshReading, nowNanos: t0 + 10_000_000))

        // 两阶段进行中：第一步遇到首楼大图大幅增高 >= 320pt，消费大增高标记供第一步二次对齐
        XCTAssertEqual(anchor.handleContentHeightChanged(2400, nowNanos: t0 + 15_000_000), .none)
        XCTAssertEqual(anchor.handleContentHeightChanged(3200, nowNanos: t0 + 25_000_000), .none)
        XCTAssertTrue(anchor.consumePendingLargePositiveGrowth(generation: started!.target.generation))
        XCTAssertFalse(anchor.consumePendingLargePositiveGrowth(generation: started!.target.generation))

        // 第二步自身滚动触发的 LazyVStack 负向缩高回声（3200 -> 2600）被吸收，不回弹也不触发二次追赶
        XCTAssertEqual(anchor.handleContentHeightChanged(2600, nowNanos: t0 + 40_000_000), .none)
        XCTAssertFalse(anchor.markScrollActionCompleted(generation: started!.target.generation, nowNanos: t0 + 60_000_000))
        XCTAssertFalse(anchor.isScrollActionPending)

        // 首楼图片异步回填增高 +240pt：直接平稳重锚到子回复 5005（并吸收自身回声）
        XCTAssertEqual(
            anchor.handleContentHeightChanged(2840, nowNanos: t0 + 250_000_000),
            .scroll(id: 5005, anchor: .center)
        )
        XCTAssertFalse(anchor.markScrollActionCompleted(generation: started!.target.generation, nowNanos: t0 + 300_000_000))
        // 小于 4pt 抖动忽略
        XCTAssertEqual(anchor.handleContentHeightChanged(2842, nowNanos: t0 + 320_000_000), .none)

        // 负向大幅缩高（-600pt，例如 LazyVStack 卸载上方估算行）绝不升级回主楼 .top 形成乒乓震荡
        XCTAssertEqual(
            anchor.handleContentHeightChanged(2240, nowNanos: t0 + 400_000_000),
            .scroll(id: 5005, anchor: .center)
        )
        XCTAssertFalse(anchor.markScrollActionCompleted(generation: started!.target.generation, nowNanos: t0 + 450_000_000))

        // 正向单帧巨幅增高 >= 320pt（首楼远程大图回填）：自动升级为两阶段重锚（受上限保护）
        XCTAssertEqual(
            anchor.handleContentHeightChanged(2900, nowNanos: t0 + 500_000_000),
            .twoPhaseScroll(anchorId: 5000, targetPostId: 5005)
        )
        _ = anchor.markScrollActionCompleted(generation: started!.target.generation, nowNanos: t0 + 560_000_000)

        // 静默窗口未到（< 1.2s）不释放，达到 1.2s 自动释放
        XCTAssertFalse(anchor.expireIfSettled(nowNanos: t0 + 1_400_000_000))
        XCTAssertTrue(anchor.expireIfSettled(nowNanos: t0 + 1_800_000_000))
        XCTAssertNil(anchor.activeTarget)
        XCTAssertEqual(anchor.handleContentHeightChanged(3800, nowNanos: t0 + 1_900_000_000), .none)

        // 用户手动触摸/拖滚阶段判定与立即让权
        XCTAssertTrue(ReaderFloorAnchorState.isUserDrivenScrollPhase(.tracking))
        XCTAssertTrue(ReaderFloorAnchorState.isUserDrivenScrollPhase(.interacting))
        XCTAssertTrue(ReaderFloorAnchorState.isUserDrivenScrollPhase(.decelerating))
        XCTAssertFalse(ReaderFloorAnchorState.isUserDrivenScrollPhase(.idle))
        XCTAssertFalse(ReaderFloorAnchorState.isUserDrivenScrollPhase(.animating))

        let quoteJump = anchor.beginJump(to: 5000, in: freshReading, nowNanos: t0 + 2_000_000_000)
        XCTAssertEqual(quoteJump?.action, .scroll(id: 5000, anchor: .top))
        anchor.cancelActiveAnchor()
        XCTAssertNil(anchor.activeTarget)
        XCTAssertEqual(anchor.handleContentHeightChanged(4200, nowNanos: t0 + 2_100_000_000), .none)

        // 切换新 focusPostId 后重新允许一次性定位
        anchor.handleFocusPostIdChanged(5000)
        let refocused = anchor.consumeInitialFocusIfNeeded(focusPostId: 5000, in: freshReading, nowNanos: t0 + 3_000_000_000)
        XCTAssertEqual(refocused?.action, .scroll(id: 5000, anchor: .top))
    }
}
