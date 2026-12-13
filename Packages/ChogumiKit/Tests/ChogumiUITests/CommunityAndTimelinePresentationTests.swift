import ChogumiModel
import ChogumiUI
import Foundation
import XCTest

final class CommunityAndTimelinePresentationTests: XCTestCase {
    private static let nowMillis: Int64 = 1_795_852_800_000 // 2026-11-28 UTC+8
    private static let shanghai = BangumiSite.displayTimeZone

    // MARK: - TimelinePresentation & Hollow Item Filtering

    func testTimelinePresentationMapsAllCategoriesAndHidesHollowItems() {
        let watchProgress = TimelineItemPresentation.resolve(cat: 4, type: 0, batch: false, subjectType: .anime)
        XCTAssertEqual(watchProgress.filter, .progress)
        XCTAssertEqual(watchProgress.shape, .subject)
        XCTAssertEqual(watchProgress.verbLabel, "看到")
        XCTAssertEqual(watchProgress.tone, .doing)
        XCTAssertTrue(watchProgress.visible)

        let readProgress = TimelineItemPresentation.resolve(cat: 4, type: 0, batch: false, subjectType: .book)
        XCTAssertEqual(readProgress.verbLabel, "读到")

        let batchAnime = TimelineItemPresentation.resolve(cat: 3, type: 2, batch: true, subjectType: .anime)
        XCTAssertEqual(batchAnime.filter, .collect)
        XCTAssertEqual(batchAnime.shape, .strip)
        XCTAssertEqual(batchAnime.verbLabel, "想看")
        XCTAssertEqual(batchAnime.tone, .wish)
        XCTAssertEqual(batchAnime.batchCountText(count: 4), "4 部动画")

        // Single-target batch items upgrade to crisp .subject row instead of a lonely 1-poster strip
        let singleTargetBatch = TimelineItemBo(
            id: 99,
            uid: 10,
            user: nil,
            cat: TimelineCategory.collect.rawValue,
            type: 10,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "魔法★探险家",
                    url: "/subject/400",
                    subject: SubjectBo(id: 400, type: .anime, name: "Magic", nameCn: "魔法★探险家")
                )
            ],
            batch: true
        )
        let singleBatchPresentation = TimelineItemPresentation.resolve(singleTargetBatch)
        XCTAssertEqual(singleBatchPresentation.shape, .subject)
        XCTAssertEqual(singleBatchPresentation.verbLabel, "在看")
        XCTAssertTrue(singleBatchPresentation.visible)

        let statusTsukkomi = TimelineItemPresentation.resolve(cat: 5, type: 1)
        XCTAssertEqual(statusTsukkomi.filter, .status)
        XCTAssertEqual(statusTsukkomi.shape, .text)

        let addFriend = TimelineItemPresentation.resolve(cat: 1, type: 2)
        XCTAssertEqual(addFriend.filter, .friend)
        XCTAssertEqual(addFriend.shape, .avatars)

        let skylight = TimelineItemPresentation.resolve(cat: 9, type: 0)
        XCTAssertFalse(skylight.visible)

        // Hollow 0-progress batch item is hidden
        let zeroBatch = TimelineItemBo(
            id: 1,
            uid: 10,
            user: nil,
            cat: TimelineCategory.progress.rawValue,
            type: 0,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "Book",
                    url: "/subject/1",
                    subject: SubjectBo(id: 1, type: .book, name: "Book", nameCn: "书"),
                    segments: [.progressBatch(epsTotal: "12", epsUpdate: 0, volsTotal: "3", volsUpdate: nil)]
                )
            ]
        )
        XCTAssertFalse(TimelineItemPresentation.resolve(zeroBatch).visible)
        XCTAssertFalse(TimelineFilter.all.accepts(zeroBatch))

        // Hollow target-less blog item is hidden
        let deletedBlog = TimelineItemBo(
            id: 2,
            uid: 10,
            user: nil,
            cat: TimelineCategory.blog.rawValue,
            type: 0,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: []
        )
        XCTAssertFalse(TimelineItemPresentation.resolve(deletedBlog).visible)
        XCTAssertFalse(TimelineFilter.blog.accepts(deletedBlog))
    }

    // MARK: - Consecutive Single-Episode Merge & Consecutive User Grouping

    func testMergeConsecutiveTimelineItemsMergesStrictDescendingSingleEpisodesOnly() {
        let ep10 = makeEpisodeProgressItem(id: 100, uid: 1, subjectId: 42, sort: 10, createdAt: 3000)
        let ep9 = makeEpisodeProgressItem(id: 99, uid: 1, subjectId: 42, sort: 9, createdAt: 2000)
        let ep8 = makeEpisodeProgressItem(id: 98, uid: 1, subjectId: 42, sort: 8, createdAt: 1000)
        let gapEp6 = makeEpisodeProgressItem(id: 97, uid: 1, subjectId: 42, sort: 6, createdAt: 900)
        let otherSubject = makeEpisodeProgressItem(id: 96, uid: 1, subjectId: 99, sort: 5, createdAt: 800)
        let otherUser = makeEpisodeProgressItem(id: 95, uid: 2, subjectId: 99, sort: 4, createdAt: 700)

        let merged = mergeConsecutiveTimelineItems([ep10, ep9, ep8, gapEp6, otherSubject, otherUser])
        XCTAssertEqual(merged.count, 4)
        XCTAssertTrue(merged[0].isMerged)
        XCTAssertEqual(merged[0].anchor.id, 100)
        XCTAssertEqual(merged[0].episodeStart, 8)
        XCTAssertEqual(merged[0].episodeEnd, 10)
        XCTAssertEqual(TimelineActionFormatting.episodeRangeText(start: merged[0].episodeStart, end: merged[0].episodeEnd!), "第 8–10 话")

        XCTAssertFalse(merged[1].isMerged)
        XCTAssertEqual(merged[1].anchor.id, 97)

        let grouped = groupConsecutiveTimelineByUser(merged)
        XCTAssertEqual(grouped.count, 2)
        XCTAssertEqual(grouped[0].uid, 1)
        XCTAssertEqual(grouped[0].items.count, 3)
        XCTAssertEqual(grouped[1].uid, 2)
        XCTAssertEqual(grouped[1].items.count, 1)
    }

    // MARK: - Scan Budget (SCAN_BUDGET = 400)

    func testScanBudgetPausesAfter400ConsecutiveMissesAndResumesFromAnchor() {
        let misses = (1...400).map { index in
            TimelineItemBo(
                id: Int64(1000 - index),
                uid: 1,
                user: nil,
                cat: TimelineCategory.status.rawValue,
                type: 1,
                createdAtMillis: Self.nowMillis,
                text: "say \(index)"
            )
        }
        XCTAssertFalse(TimelineScanBudget.isPaused(items: misses, filter: .all, resumeAfterId: nil))
        XCTAssertTrue(TimelineScanBudget.isPaused(items: misses, filter: .blog, resumeAfterId: nil))

        // Resuming after the last item clears the pause until another 400 misses arrive
        let resumeId = misses.last?.id
        XCTAssertFalse(TimelineScanBudget.isPaused(items: misses, filter: .blog, resumeAfterId: resumeId))

        // Explicit retry must pass through when loadMoreError is set; background scan must stop on error.
        XCTAssertTrue(
            TimelineScanBudget.shouldInvokeLoadMore(
                hasNextOffset: true,
                hasLoadMoreError: true,
                retryFailedPage: true
            )
        )
        XCTAssertFalse(
            TimelineScanBudget.shouldInvokeLoadMore(
                hasNextOffset: true,
                hasLoadMoreError: true,
                retryFailedPage: false
            )
        )
        XCTAssertFalse(
            TimelineScanBudget.shouldInvokeLoadMore(
                hasNextOffset: false,
                hasLoadMoreError: false,
                retryFailedPage: true
            )
        )
    }

    // MARK: - Timeline Detail State Optimistic Reaction Idempotency

    func testTimelineDetailStateOptimisticReactionIsIdempotent() {
        let item = TimelineItemBo(
            id: 500,
            uid: 7,
            user: nil,
            cat: TimelineCategory.status.rawValue,
            type: 1,
            createdAtMillis: Self.nowMillis,
            text: "hello",
            reactions: [CommentReactionBo(value: 79, others: [ReactionUserBo(id: 1, username: "a", nickname: "A")], selected: false)],
            reactionTarget: .status
        )
        let opened = TimelineDetailState().opened(item: item)
        let pending = opened.reacting(value: 79)
        XCTAssertTrue(pending.hasPendingReaction)
        let shownPending = pending.shownReactions(for: item)
        XCTAssertEqual(shownPending.first?.count, 2)
        XCTAssertEqual(shownPending.first?.selected, true)

        // Even after repository updates item optimistically, calling shownReactions remains idempotent
        let updatedItem = TimelineItemBo(
            id: 500,
            uid: 7,
            user: nil,
            cat: TimelineCategory.status.rawValue,
            type: 1,
            createdAtMillis: Self.nowMillis,
            text: "hello",
            reactions: shownPending,
            reactionTarget: .status
        )
        let shownAgain = pending.shownReactions(for: updatedItem)
        XCTAssertEqual(shownAgain.first?.count, 2)
        XCTAssertEqual(shownAgain.first?.selected, true)
    }

    // MARK: - Timeline Action Formatting

    func testProgressBatchFormattingSkipsZeroAndDoubleQuestionMarks() {
        XCTAssertEqual(
            TimelineActionFormatting.progressBatchText(epsTotal: "24", epsUpdate: 6, volsTotal: "??", volsUpdate: 2),
            "6 话、2 卷"
        )
        XCTAssertEqual(
            TimelineActionFormatting.progressBatchText(epsTotal: "12", epsUpdate: nil, volsTotal: "??", volsUpdate: nil),
            "共 12 话"
        )
        XCTAssertEqual(
            TimelineActionFormatting.progressBatchText(epsTotal: "??", epsUpdate: nil, volsTotal: "0", volsUpdate: nil),
            ""
        )
    }

    // MARK: - Community Presentation & Zero Middle-Dot Discipline

    func testCommunityTopicRowProjectionHidesRedundantLabelsAndFormatsRelativeTime() {
        let groupTopic = CommunityTopicBo(
            key: "group-1",
            webURL: "https://bgm.tv/group/topic/1",
            title: "秋季番感想",
            source: .group(GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840)),
            author: UserBo(id: 1, username: "u1", nickname: "霜月"),
            replies: 42,
            updatedAtMillis: Self.nowMillis
        )

        let postProjection = CommunityPresentation.projectTopicRow(
            groupTopic,
            kind: .posts,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertEqual(postProjection.subtitleParts, ["靠谱人生茶话会", "霜月"])
        XCTAssertEqual(postProjection.authorLabel, "霜月")
        XCTAssertEqual(postProjection.sourceLabel, "靠谱人生茶话会")
        XCTAssertEqual(postProjection.replyCount, 42)
        XCTAssertEqual(postProjection.dateText, "刚刚")

        let minutesAgoTopic = CommunityTopicBo(
            key: "group-2",
            webURL: "https://bgm.tv/group/topic/2",
            title: "分钟前话题",
            source: .group(GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840)),
            author: UserBo(id: 1, username: "u1", nickname: "霜月"),
            replies: 0,
            updatedAtMillis: Self.nowMillis - 5 * 60_000
        )
        let minutesProjection = CommunityPresentation.projectTopicRow(
            minutesAgoTopic,
            kind: .posts,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertEqual(minutesProjection.dateText, "5 分钟前")
        XCTAssertEqual(minutesProjection.replyCount, 0)

        let yesterdayTopic = CommunityTopicBo(
            key: "group-3",
            webURL: "https://bgm.tv/group/topic/3",
            title: "昨天话题",
            source: .group(GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840)),
            author: UserBo(id: 1, username: "u1", nickname: "霜月"),
            replies: 120,
            updatedAtMillis: Self.nowMillis - 24 * 3_600_000
        )
        let yesterdayProjection = CommunityPresentation.projectTopicRow(
            yesterdayTopic,
            kind: .posts,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertEqual(yesterdayProjection.dateText, "昨天")

        let olderTopic = CommunityTopicBo(
            key: "group-4",
            webURL: "https://bgm.tv/group/topic/4",
            title: "十天前话题",
            source: .group(GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840)),
            author: UserBo(id: 1, username: "u1", nickname: "霜月"),
            replies: 3,
            updatedAtMillis: Self.nowMillis - 10 * 86_400_000
        )
        let olderProjection = CommunityPresentation.projectTopicRow(
            olderTopic,
            kind: .posts,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertEqual(olderProjection.dateText, "11 月 18 日")

        let inGroupProjection = CommunityPresentation.projectTopicRow(
            groupTopic,
            kind: .inGroup,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertEqual(inGroupProjection.subtitleParts, ["霜月"])
        XCTAssertNil(inGroupProjection.sourceLabel)
        XCTAssertEqual(inGroupProjection.authorLabel, "霜月")

        let monoTopic = CommunityTopicBo(
            key: "crt-1",
            webURL: "https://bgm.tv/character/1",
            title: "菲伦",
            source: .mono(type: .character, imageURL: nil),
            replies: 18,
            updatedAtMillis: Self.nowMillis
        )
        let monoInAll = CommunityPresentation.projectTopicRow(
            monoTopic,
            kind: .monos,
            rakuenFilter: .all,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertEqual(monoInAll.subtitleParts, ["角色"])

        let monoInCharacter = CommunityPresentation.projectTopicRow(
            monoTopic,
            kind: .monos,
            rakuenFilter: .character,
            nowMillis: Self.nowMillis,
            timeZone: Self.shanghai
        )
        XCTAssertTrue(monoInCharacter.subtitleParts.isEmpty)
    }

    @MainActor
    func testCommunityRedesignedSharedPrimitivesContracts() {
        XCTAssertEqual(CommunityLayoutMetrics.topicAvatarSize, 40)
        XCTAssertEqual(
            CommunityLayoutMetrics.topicDividerLeadingInset,
            ChogumiReadingMetrics.horizontalMargin + CommunityLayoutMetrics.topicAvatarSize + ChogumiSpacing.sm
        )
        XCTAssertEqual(TimelineLayoutMetrics.authorAvatarSize, 36)
        XCTAssertEqual(
            TimelineLayoutMetrics.contentLeadingInset,
            ChogumiReadingMetrics.horizontalMargin + TimelineLayoutMetrics.authorAvatarSize + ChogumiSpacing.sm
        )

        XCTAssertEqual(ChogumiPostReplyCountLabel.accessibilitySummary(for: 0), "0 条回复")
        XCTAssertEqual(ChogumiPostReplyCountLabel.accessibilitySummary(for: -5), "0 条回复")
        XCTAssertEqual(ChogumiPostReplyCountLabel.accessibilitySummary(for: 2458), "2458 条回复")
        XCTAssertFalse(ChogumiPostReplyCountLabel.isHot(count: 0))
        XCTAssertFalse(ChogumiPostReplyCountLabel.isHot(count: 99))
        XCTAssertTrue(ChogumiPostReplyCountLabel.isHot(count: 100))
        XCTAssertTrue(ChogumiPostReplyCountLabel.isHot(count: 2458))

        _ = ChogumiFeatheredDivider()
        _ = ChogumiFeatheredDivider(leadingInset: 0, trailingInset: 0, fadeLeading: false, fadeTrailing: true)
        _ = ChogumiOpposingMetaRow(leadingText: "Oval", trailingText: "靠谱人生茶话会")
        _ = ChogumiOpposingMetaRow(leadingText: "流星来临之夜", trailingText: nil)
        _ = ChogumiPostReplyCountLabel(count: 0)
        _ = ChogumiPostReplyCountLabel(count: 2458)
    }

    func testCommunityFormattingAndWebFallbackPolicies() {
        XCTAssertEqual(CommunityPresentation.formatCompactCount(9_840), "9840")
        XCTAssertEqual(CommunityPresentation.formatCompactCount(112_840), "11.3 万")
        XCTAssertEqual(CommunityPresentation.membersCountText(112_840), "11.3 万 成员")
        XCTAssertEqual(CommunityPresentation.rakuenEndText(for: .group), "已经到底了")
        XCTAssertEqual(CommunityPresentation.rakuenEndText(for: .episode), "仅列出最近 200 条超展开讨论")

        XCTAssertTrue(CommunityPresentation.shouldOfferGroupWebFallback(for: .rejected(.webLoginRequired)))
        XCTAssertTrue(CommunityPresentation.shouldOfferGroupWebFallback(for: .rejected(.groupMembershipUnavailable)))
        XCTAssertFalse(CommunityPresentation.shouldOfferGroupWebFallback(for: .offline))

        let group = GroupBo(
            summary: GroupSummaryBo(name: "boring", title: "茶话会", members: 112_840),
            description: "desc",
            topics: 48_219,
            createdAtMillis: 1_230_768_000_000, // 2009-01-01 UTC
            joined: true
        )
        let parts = CommunityPresentation.groupHeaderMetaParts(group: group, timeZone: Self.shanghai)
        XCTAssertEqual(parts, ["11.3 万 成员", "2009 年创建", "4.8 万 讨论"])
        for part in parts {
            XCTAssertFalse(part.contains("·"))
            XCTAssertFalse(part.contains("•"))
        }

        XCTAssertFalse(CommunityPresentation.shouldShowCollapsedGroupTitle(scrollOffsetY: 50))
        XCTAssertTrue(CommunityPresentation.shouldShowCollapsedGroupTitle(scrollOffsetY: 80))
        XCTAssertFalse(CommunityPresentation.shouldShowCollapsedGroupTitle(scrollOffsetY: .nan))

        let draft = TopicReplyDraft(
            topicType: .group,
            topicId: 10,
            topicTitle: "Topic",
            postId: 20,
            replyTo: 20,
            floor: "#7",
            quoteAuthor: "霜月",
            text: "draft",
            updatedAtMillis: Self.nowMillis
        )
        XCTAssertEqual(CommunityPresentation.draftTargetLabel(for: draft), "回复 #7 霜月")
    }

    // MARK: - Turnstile Message Origin & Main-Frame Security Parsing

    func testTurnstileChallengeMessageEnforcesMainFrameAndNextOrigin() {
        XCTAssertEqual(
            TurnstileChallengeMessage.parse(data: "verified:abc-token", isMainFrame: true, originHost: "next.bgm.tv"),
            .verified(token: "abc-token")
        )
        XCTAssertEqual(
            TurnstileChallengeMessage.parse(data: "failed", isMainFrame: true, originHost: "next.bgm.tv"),
            .failed
        )
        XCTAssertNil(
            TurnstileChallengeMessage.parse(data: "verified:abc-token", isMainFrame: false, originHost: "next.bgm.tv")
        )
        XCTAssertNil(
            TurnstileChallengeMessage.parse(data: "verified:abc-token", isMainFrame: true, originHost: "evil.example.com")
        )
        XCTAssertNil(
            TurnstileChallengeMessage.parse(data: "verified:   ", isMainFrame: true, originHost: "next.bgm.tv")
        )
        XCTAssertNil(
            TurnstileChallengeMessage.parse(data: "unknown", isMainFrame: true, originHost: "next.bgm.tv")
        )
        XCTAssertTrue(TurnstileChallengeMessage.htmlDocument(isDark: true).contains("theme: 'dark'"))
        XCTAssertTrue(TurnstileChallengeMessage.htmlDocument(isDark: false).contains("theme: 'light'"))
    }

    func testTurnstileChallengeMessageHTMLAndPaddedFramePreventBorderClipping() {
        XCTAssertGreaterThan(TurnstileChallengeMessage.widgetFrameWidth, TurnstileChallengeMessage.widgetWidth)
        XCTAssertGreaterThan(TurnstileChallengeMessage.widgetFrameHeight, TurnstileChallengeMessage.widgetHeight)
        XCTAssertEqual(TurnstileChallengeMessage.widgetFrameWidth, 304)
        XCTAssertEqual(TurnstileChallengeMessage.widgetFrameHeight, 73)

        for isDark in [false, true] {
            let html = TurnstileChallengeMessage.htmlDocument(isDark: isDark)
            XCTAssertTrue(
                html.contains("content=\"width=device-width, initial-scale=1.0, user-scalable=no\""),
                "Turnstile HTML viewport must use device-width for 1:1 padded WebView layout"
            )
            XCTAssertFalse(
                html.contains("content=\"width=300"),
                "Turnstile HTML viewport must not lock width to exact 300px"
            )
            XCTAssertTrue(
                html.contains("#widget, #widget > div { display: flex; align-items: center; justify-content: center; line-height: 0; font-size: 0; }"),
                "Turnstile HTML must zero line-height and font-size on #widget wrapper to prevent inline baseline shift"
            )
            XCTAssertTrue(
                html.contains("#widget iframe { display: block; }"),
                "Turnstile HTML must render #widget iframe as block to eliminate HTML5 baseline descender space"
            )
        }
    }

    // MARK: - Group Topic Target Picker Policy

    func testGroupTopicTargetPickerPolicyGatesOpeningPreservesSameGroupAndFiltersGroups() {
        let boring = GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840)
        let anime = GroupSummaryBo(name: "anime", title: "动画讨论", members: 43_200)
        let tech = GroupSummaryBo(name: "dev_ios", title: "Swift 研发小组", members: 1_250)
        let groups = [boring, anime, tech]

        XCTAssertTrue(
            GroupTopicTargetPickerPolicy.canOpenPicker(
                isGroupLocked: false,
                isSubmitting: false,
                isTurnstilePresented: false,
                availableGroups: groups
            )
        )
        XCTAssertFalse(
            GroupTopicTargetPickerPolicy.canOpenPicker(
                isGroupLocked: true,
                isSubmitting: false,
                isTurnstilePresented: false,
                availableGroups: groups
            )
        )
        XCTAssertFalse(
            GroupTopicTargetPickerPolicy.canOpenPicker(
                isGroupLocked: false,
                isSubmitting: true,
                isTurnstilePresented: false,
                availableGroups: groups
            )
        )
        XCTAssertFalse(
            GroupTopicTargetPickerPolicy.canOpenPicker(
                isGroupLocked: false,
                isSubmitting: false,
                isTurnstilePresented: true,
                availableGroups: groups
            )
        )
        XCTAssertFalse(
            GroupTopicTargetPickerPolicy.canOpenPicker(
                isGroupLocked: false,
                isSubmitting: false,
                isTurnstilePresented: false,
                availableGroups: []
            )
        )

        // Selecting the already-selected group keeps current title/body/draft untouched.
        XCTAssertEqual(
            GroupTopicTargetPickerPolicy.resolveSelection(
                candidate: boring,
                currentGroupName: "boring",
                isGroupLocked: false,
                isSubmitting: false
            ),
            .keepCurrent
        )

        // Switching to a different group triggers per-group draft isolation transition.
        XCTAssertEqual(
            GroupTopicTargetPickerPolicy.resolveSelection(
                candidate: anime,
                currentGroupName: "boring",
                isGroupLocked: false,
                isSubmitting: false
            ),
            .switchGroup(from: "boring", to: anime)
        )

        // Locked, submitting, or blank-name group transitions are ignored.
        XCTAssertEqual(
            GroupTopicTargetPickerPolicy.resolveSelection(
                candidate: anime,
                currentGroupName: "boring",
                isGroupLocked: true,
                isSubmitting: false
            ),
            .ignored
        )
        XCTAssertEqual(
            GroupTopicTargetPickerPolicy.resolveSelection(
                candidate: anime,
                currentGroupName: "boring",
                isGroupLocked: false,
                isSubmitting: true
            ),
            .ignored
        )
        XCTAssertEqual(
            GroupTopicTargetPickerPolicy.resolveSelection(
                candidate: GroupSummaryBo(name: "   ", title: "无效小组"),
                currentGroupName: "boring",
                isGroupLocked: false,
                isSubmitting: false
            ),
            .ignored
        )

        // Filtering preserves original pinned-first order and matches title or slug case-insensitively.
        XCTAssertEqual(GroupTopicTargetPickerPolicy.filterGroups(groups, query: "   "), groups)
        XCTAssertEqual(GroupTopicTargetPickerPolicy.filterGroups(groups, query: "茶话"), [boring])
        XCTAssertEqual(GroupTopicTargetPickerPolicy.filterGroups(groups, query: "SWIFT"), [tech])
        XCTAssertEqual(GroupTopicTargetPickerPolicy.filterGroups(groups, query: "dev_"), [tech])
        XCTAssertTrue(GroupTopicTargetPickerPolicy.filterGroups(groups, query: "不存在").isEmpty)
    }

    // MARK: - Shared Group Icon CoverAmbientPalette Resolution

    private struct StubGroupIconMediaResolver: MediaURLResolving {
        func coverURL(raw: String?, quality: CoverQuality) -> URL? {
            raw.flatMap(URL.init(string:))
        }
        func thumbnailURLs(for raw: String?) -> [URL] { [] }
        func smileyURL(code: String) -> URL? { nil }
        func resolveBBCodeImageURL(raw: String?) -> URL? { raw.flatMap(URL.init(string:)) }
        func canonicalCoverKey(for raw: String?) -> String? {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return nil
            }
            return raw
                .replacingOccurrences(of: "/pic/icon/s/", with: "/pic/icon/l/")
                .replacingOccurrences(of: "/pic/icon/m/", with: "/pic/icon/l/")
        }
    }

    func testGroupIconAmbientPaletteUsesCanonicalKeyCacheAndStableFallback() {
        let resolver = StubGroupIconMediaResolver()
        let keyA = ChogumiGroupIconView.canonicalPaletteKey(
            rawURL: "https://lain.bgm.tv/pic/icon/l/000/00/03/364.jpg",
            resolver: resolver
        )
        let keyB = ChogumiGroupIconView.canonicalPaletteKey(
            rawURL: "https://lain.bgm.tv/pic/icon/s/000/00/03/364.jpg",
            resolver: resolver
        )
        XCTAssertEqual(keyA, keyB)
        XCTAssertNil(ChogumiGroupIconView.canonicalPaletteKey(rawURL: "   ", resolver: resolver))

        let fallback1 = ChogumiGroupIconView.fallbackAmbientPalette(seedKey: "boring")
        let fallback2 = ChogumiGroupIconView.fallbackAmbientPalette(seedKey: "boring")
        XCTAssertEqual(fallback1, fallback2)

        let cachedPalette = CoverAmbientPalette(
            darkCrest: AmbientRGB(r: 0.25, g: 0.12, b: 0.18),
            darkSeam: AmbientRGB(r: 0.14, g: 0.08, b: 0.10),
            darkAfterglow: AmbientRGB(r: 0.08, g: 0.04, b: 0.06),
            lightCrest: AmbientRGB(r: 0.90, g: 0.84, b: 0.86),
            lightSeam: AmbientRGB(r: 0.94, g: 0.90, b: 0.92),
            lightAfterglow: AmbientRGB(r: 0.96, g: 0.94, b: 0.95)
        )
        let uniqueRawURL = "https://lain.bgm.tv/pic/icon/l/000/99/99/\(UUID().uuidString).jpg"
        let canonical = ChogumiGroupIconView.canonicalPaletteKey(rawURL: uniqueRawURL, resolver: resolver)!
        let cache = CoverAmbientPaletteCache()
        cache.store(cachedPalette, forKey: canonical)

        let resolved = ChogumiGroupIconView.resolveImmediatePalette(
            rawURL: uniqueRawURL,
            resolver: resolver,
            cache: cache
        )
        XCTAssertEqual(resolved, cachedPalette)
        XCTAssertNil(ChogumiGroupIconView.resolveImmediatePalette(rawURL: nil, resolver: resolver, cache: cache))
    }

    // MARK: - Timeline Feed Scope & Detail Full-Content Projection

    func testTimelineFeedScopePolicyResolvesGuestAllLoggedInSelectionHighlightAndFriendBadge() {
        // Guests always resolve to .all regardless of stored selection, never highlight scope, and never show friend badges.
        XCTAssertEqual(
            TimelineFeedScope.resolvedScope(selected: .friends, isAuthenticated: false),
            .all
        )
        XCTAssertEqual(
            TimelineFeedScope.resolvedScope(selected: .all, isAuthenticated: false),
            .all
        )
        XCTAssertFalse(
            TimelineFeedScope.shouldHighlightFilterIcon(
                effectiveScope: .all,
                filter: .all,
                isAuthenticated: false
            )
        )
        XCTAssertTrue(
            TimelineFeedScope.shouldHighlightFilterIcon(
                effectiveScope: .all,
                filter: .status,
                isAuthenticated: false
            )
        )
        XCTAssertFalse(
            TimelineFeedScope.showsFriendBadge(
                for: 42,
                effectiveScope: .all,
                isAuthenticated: false,
                friendIds: [42]
            )
        )

        // Logged-in users honor selected scope, highlight icon on .all or non-.all filter, and show friend badge only in .all.
        XCTAssertEqual(
            TimelineFeedScope.resolvedScope(selected: .friends, isAuthenticated: true),
            .friends
        )
        XCTAssertEqual(
            TimelineFeedScope.resolvedScope(selected: .all, isAuthenticated: true),
            .all
        )
        XCTAssertFalse(
            TimelineFeedScope.shouldHighlightFilterIcon(
                effectiveScope: .friends,
                filter: .all,
                isAuthenticated: true
            )
        )
        XCTAssertTrue(
            TimelineFeedScope.shouldHighlightFilterIcon(
                effectiveScope: .all,
                filter: .all,
                isAuthenticated: true
            )
        )
        XCTAssertTrue(
            TimelineFeedScope.shouldHighlightFilterIcon(
                effectiveScope: .friends,
                filter: .collect,
                isAuthenticated: true
            )
        )
        XCTAssertFalse(
            TimelineFeedScope.showsFriendBadge(
                for: 42,
                effectiveScope: .friends,
                isAuthenticated: true,
                friendIds: [42]
            )
        )
        XCTAssertTrue(
            TimelineFeedScope.showsFriendBadge(
                for: 42,
                effectiveScope: .all,
                isAuthenticated: true,
                friendIds: [42, 99]
            )
        )
        XCTAssertFalse(
            TimelineFeedScope.showsFriendBadge(
                for: 7,
                effectiveScope: .all,
                isAuthenticated: true,
                friendIds: [42, 99]
            )
        )
        XCTAssertFalse(
            TimelineFeedScope.showsFriendBadge(
                for: 0,
                effectiveScope: .all,
                isAuthenticated: true,
                friendIds: [0, 42]
            )
        )
    }

    func testTimelineDetailContentPresentationProjectsFullBodyAndAllTargets() {
        // 1. Single subject collection with long BBCode comment in target.description (item.text empty):
        let longComment = "[b]完结撒花[/b]\n第一段很长的短评。\n第二段带剧透 [mask]结局真神[/mask] 与第三段总结。"
        let subjectA = SubjectBo(id: 101, type: .anime, name: "Frieren", nameCn: "葬送的芙莉莲")
        let subjectItem = TimelineItemBo(
            id: 1001,
            uid: 10,
            user: UserBo(id: 10, username: "u10", nickname: "辛美尔"),
            cat: TimelineCategory.collect.rawValue,
            type: 6,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "葬送的芙莉莲",
                    url: "/subject/101",
                    subject: subjectA,
                    description: longComment,
                    rating: 9
                )
            ]
        )
        let subjectDetail = TimelineDetailContentPresentation.resolve(subjectItem)
        XCTAssertEqual(subjectDetail.shape, .subject)
        XCTAssertEqual(subjectDetail.bodyBBCode, longComment)
        XCTAssertEqual(subjectDetail.targets.count, 1)
        XCTAssertFalse(subjectDetail.showsBodyBeforeTargets)
        // Subject jump-card subtitle never repeats target.description.
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetSubtitle(for: subjectDetail.targets[0], shape: .subject),
            ""
        )

        // 2. Single-episode progress keeps primary subject target (avoiding redundant/empty episode card) and formats segment.
        let epProgressItem = TimelineItemBo(
            id: 1002,
            uid: 10,
            user: nil,
            cat: TimelineCategory.progress.rawValue,
            type: 2,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "葬送的芙莉莲",
                    url: "/subject/101",
                    subject: subjectA,
                    segments: [.episodeProgress(sort: 12, name: "真正的勇者")]
                ),
                TimelineTargetBo(title: "", url: "/ep/9999"),
            ]
        )
        let epDetail = TimelineDetailContentPresentation.resolve(epProgressItem)
        XCTAssertEqual(epDetail.shape, .subject)
        XCTAssertEqual(epDetail.targets.count, 1)
        XCTAssertEqual(epDetail.targets[0].subject?.id, 101)
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetSubtitle(for: epDetail.targets[0], shape: .subject),
            "第 12 话 真正的勇者"
        )

        // 3. Batch subject strip preserves ALL targets AND per-target BBCode comments.
        let subjectB = SubjectBo(id: 102, type: .anime, name: "Dungeon Meshi", nameCn: "迷宫饭")
        let stripItem = TimelineItemBo(
            id: 1003,
            uid: 10,
            user: nil,
            cat: TimelineCategory.collect.rawValue,
            type: 6,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "葬送的芙莉莲",
                    url: "/subject/101",
                    subject: subjectA,
                    description: "  第一部评语 [b]好看[/b]  "
                ),
                TimelineTargetBo(
                    title: "迷宫饭",
                    url: "/subject/102",
                    subject: subjectB,
                    description: "第二部评语"
                ),
            ],
            batch: true
        )
        let stripDetail = TimelineDetailContentPresentation.resolve(stripItem)
        XCTAssertEqual(stripDetail.shape, .strip)
        XCTAssertEqual(stripDetail.targets.count, 2)
        XCTAssertEqual(stripDetail.headerVerbText, "看过 2 部动画")
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetCommentBBCode(for: stripDetail.targets[0], shape: .strip),
            "第一部评语 [b]好看[/b]"
        )
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetCommentBBCode(for: stripDetail.targets[1], shape: .strip),
            "第二部评语"
        )
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetCommentBBCode(for: subjectDetail.targets[0], shape: .subject),
            ""
        )

        // 4. Multi-friend addition preserves ALL friends and exposes cleaned sign subtitle.
        let friendItem = TimelineItemBo(
            id: 1004,
            uid: 10,
            user: nil,
            cat: TimelineCategory.daily.rawValue,
            type: 2,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(title: "菲伦", url: "/user/fern", description: "魔法使"),
                TimelineTargetBo(title: "休塔尔克", url: "/user/stark", description: "战士"),
                TimelineTargetBo(title: "海塔", url: "/user/heiter", description: ""),
            ]
        )
        let friendDetail = TimelineDetailContentPresentation.resolve(friendItem)
        XCTAssertEqual(friendDetail.shape, .avatars)
        XCTAssertEqual(friendDetail.targets.count, 3)
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetSubtitle(for: friendDetail.targets[0], shape: .avatars),
            "魔法使"
        )

        // 5. Blog titleCard lifts full summary into bodyBBCode while leaving jump card subtitle empty.
        let blogItem = TimelineItemBo(
            id: 1005,
            uid: 10,
            user: nil,
            cat: TimelineCategory.blog.rawValue,
            type: 0,
            createdAtMillis: Self.nowMillis,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "年度动画总结",
                    url: "/blog/777",
                    description: "完整日志摘要第一段\n第二段"
                )
            ]
        )
        let blogDetail = TimelineDetailContentPresentation.resolve(blogItem)
        XCTAssertEqual(blogDetail.shape, .titleCard)
        XCTAssertEqual(blogDetail.bodyBBCode, "完整日志摘要第一段\n第二段")
        XCTAssertEqual(blogDetail.targets.count, 1)
        XCTAssertEqual(
            TimelineDetailContentPresentation.targetSubtitle(for: blogDetail.targets[0], shape: .titleCard),
            ""
        )

        // 6. Pure text status & line shapes show body before targets and filter empty URLs.
        let statusItem = TimelineItemBo(
            id: 1006,
            uid: 10,
            user: nil,
            cat: TimelineCategory.status.rawValue,
            type: 1,
            createdAtMillis: Self.nowMillis,
            text: "  今天天气真好  ",
            targets: [TimelineTargetBo(title: "空链接", url: "  ")]
        )
        let statusDetail = TimelineDetailContentPresentation.resolve(statusItem)
        XCTAssertEqual(statusDetail.shape, .text)
        XCTAssertEqual(statusDetail.bodyBBCode, "今天天气真好")
        XCTAssertTrue(statusDetail.targets.isEmpty)
        XCTAssertTrue(statusDetail.showsBodyBeforeTargets)
    }

    // MARK: - Helpers

    private func makeEpisodeProgressItem(
        id: Int64,
        uid: Int,
        subjectId: Int,
        sort: Double,
        createdAt: Int64
    ) -> TimelineItemBo {
        TimelineItemBo(
            id: id,
            uid: uid,
            user: UserBo(id: uid, username: "u\(uid)", nickname: "User \(uid)"),
            cat: TimelineCategory.progress.rawValue,
            type: 2,
            createdAtMillis: createdAt,
            text: "",
            targets: [
                TimelineTargetBo(
                    title: "Anime \(subjectId)",
                    url: "/subject/\(subjectId)",
                    subject: SubjectBo(id: subjectId, type: .anime, name: "Anime \(subjectId)", nameCn: "动画 \(subjectId)"),
                    segments: [.episodeProgress(sort: sort, name: "Ep \(Int(sort))")]
                )
            ]
        )
    }
}
