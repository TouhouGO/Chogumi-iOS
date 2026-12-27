import ChogumiModel
import ChogumiUI
import XCTest

final class ReactionUsersPresentationTests: XCTestCase {
    func testDollarsGroupsKeepWireIdentityAvatarAndViewerFirst() throws {
        let reactions = [
            7: DollarsReaction(code: "(bgm67)", nickname: "七", avatar: "https://lain.bgm.tv/pic/user/m/7.jpg"),
            42: DollarsReaction(code: "(bgm67)", nickname: "四二"),
            3: DollarsReaction(code: "bgm67"),
            11: DollarsReaction(code: "🎉"),
        ]
        let groups = DollarsReactionGroup.groups(reactions, viewer: 42)
        XCTAssertEqual(groups.count, 3)
        let selected = try XCTUnwrap(groups.first(where: \.selected))
        XCTAssertEqual(selected.id, "(bgm67)")
        XCTAssertEqual(selected.members.map(\.displayName), ["我", "七"])
        XCTAssertEqual(selected.members.map(\.userKey), ["42", "7"])
        XCTAssertEqual(selected.members.last?.avatarURL, reactions[7]?.avatar)
        XCTAssertNil(groups.first { $0.id == "🎉" }?.value)
        XCTAssertNotNil(selected.value)
        XCTAssertEqual(DollarsReaction.wire(for: selected.value, current: nil), "(bgm67)")
        XCTAssertEqual(DollarsReaction.wire(for: nil, current: reactions[3]), "bgm67")
        XCTAssertEqual(DollarsReaction.wire(for: nil, current: reactions[11]), "🎉")
        XCTAssertTrue(DollarsReactionGroup.groups([:], viewer: 42).isEmpty)
    }

    private let sampleReactions = [
        CommentReactionBo(
            value: 79,
            others: [
                ReactionUserBo(id: 2, username: "u2", nickname: "甲"),
                ReactionUserBo(id: 3, username: "u3", nickname: ""),
            ],
            selected: true
        ),
        CommentReactionBo(
            value: 54,
            others: [
                ReactionUserBo(id: 4, username: "u4", nickname: "丁"),
            ],
            selected: false
        ),
    ]

    func testSelectedReactionPlacesMeFirstAndFallsBackEmptyNicknameToUsername() {
        let me = SignedInAccount(userId: 42, username: "me")
        let projection = ReactionUsersSheetProjection.resolve(
            reactions: sampleReactions,
            requestedValue: 79,
            signedInAccount: me
        )

        XCTAssertNotNil(projection)
        XCTAssertEqual(projection?.selectedReaction.value, 79)
        XCTAssertEqual(projection?.selectedReaction.count, 3)
        XCTAssertEqual(projection?.activeReactions.map(\.value), [79, 54])
        XCTAssertEqual(projection?.members.map(\.displayName), ["我", "甲", "u3"])
        XCTAssertEqual(projection?.members.map(\.userKey), ["me", "u2", "u3"])
        XCTAssertEqual(projection?.members.first?.isMe, true)
    }

    func testSwitchingToUnselectedReactionOmitsMeAndShowsOtherMembers() {
        let me = SignedInAccount(userId: 42, username: "me")
        let projection = ReactionUsersSheetProjection.resolve(
            reactions: sampleReactions,
            requestedValue: 54,
            signedInAccount: me
        )

        XCTAssertEqual(projection?.selectedReaction.value, 54)
        XCTAssertEqual(projection?.members.map(\.displayName), ["丁"])
        XCTAssertEqual(projection?.members.map(\.userKey), ["u4"])
    }

    func testFallsBackToFirstActiveReactionWhenRequestedReactionDisappears() {
        let me = SignedInAccount(userId: 42, username: "me")
        let projection = ReactionUsersSheetProjection.resolve(
            reactions: sampleReactions,
            requestedValue: 140,
            signedInAccount: me
        )

        XCTAssertEqual(projection?.selectedReaction.value, 79)
        XCTAssertEqual(projection?.members.map(\.displayName), ["我", "甲", "u3"])
    }

    func testReturnsNilWhenAllReactionsDropToZero() {
        let emptyOrZero = [
            CommentReactionBo(value: 79, others: [], selected: false),
            CommentReactionBo(value: 54, others: [], selected: false),
        ]
        XCTAssertNil(
            ReactionUsersSheetProjection.resolve(
                reactions: emptyOrZero,
                requestedValue: 79,
                signedInAccount: SignedInAccount(userId: 42, username: "me")
            )
        )
        XCTAssertNil(
            ReactionUsersSheetProjection.resolve(
                reactions: [],
                requestedValue: 79,
                signedInAccount: nil
            )
        )
    }

    func testDeduplicatesSignedInUserIfPresentInOthers() {
        let me = SignedInAccount(userId: 42, username: "me")
        let duplicated = [
            CommentReactionBo(
                value: 79,
                others: [
                    ReactionUserBo(id: 42, username: "me", nickname: "我自己"),
                    ReactionUserBo(id: 2, username: "u2", nickname: "甲"),
                ],
                selected: true
            ),
        ]
        let projection = ReactionUsersSheetProjection.resolve(
            reactions: duplicated,
            requestedValue: 79,
            signedInAccount: me
        )
        XCTAssertEqual(projection?.members.map(\.displayName), ["我", "甲"])
        XCTAssertEqual(projection?.members.map(\.userKey), ["me", "u2"])
    }

    func testFindCommentItemResolvesBothAnchorAndNestedReplies() {
        let anchor = CommentItemBo(
            id: 10,
            mainId: 1,
            relatedId: 0,
            creatorId: 2,
            creatorNickname: "甲",
            creatorUsername: "u2",
            creatorAvatar: nil,
            content: "主楼",
            createdAtMillis: 0,
            state: .normal,
            reactions: sampleReactions
        )
        let nestedReply = CommentItemBo(
            id: 11,
            mainId: 1,
            relatedId: 10,
            creatorId: 3,
            creatorNickname: "乙",
            creatorUsername: "u3",
            creatorAvatar: nil,
            content: "子回复",
            createdAtMillis: 0,
            state: .normal,
            reactions: [sampleReactions[1]]
        )
        let threads = [CommentThreadBo(anchor: anchor, replies: [nestedReply])]

        XCTAssertEqual(ReactionUsersSheetProjection.findCommentItem(in: threads, id: 10)?.id, 10)
        XCTAssertEqual(ReactionUsersSheetProjection.findCommentItem(in: threads, id: 11)?.id, 11)
        XCTAssertNil(ReactionUsersSheetProjection.findCommentItem(in: threads, id: 999))
    }

    @MainActor
    func testReactionUsersStateTransitionsForCommentAndTimelineTargets() {
        let state = ReactionUsersState()
        XCTAssertFalse(state.isPresented)
        XCTAssertNil(state.commentId)
        XCTAssertNil(state.timelineId)

        state.open(commentId: 7, value: 54)
        XCTAssertTrue(state.isPresented)
        XCTAssertEqual(state.commentId, 7)
        XCTAssertNil(state.timelineId)
        XCTAssertEqual(state.reactionValue, 54)

        state.select(value: 79)
        XCTAssertEqual(state.commentId, 7)
        XCTAssertEqual(state.reactionValue, 79)

        state.openTimeline(id: 987_654_321, value: 104)
        XCTAssertNil(state.commentId)
        XCTAssertEqual(state.timelineId, 987_654_321)
        XCTAssertEqual(state.reactionValue, 104)

        state.close()
        XCTAssertFalse(state.isPresented)
        XCTAssertNil(state.selection)
    }

    @MainActor
    func testZoomAnchorPreservesTriggerAcrossTabSwitchesAndDropsWhenOriginCountHitsZero() {
        let state = ReactionUsersState()
        let chipAnchor = ReactionUsersZoomAnchor(
            target: .comment(42),
            reactionValue: 54,
            sourceKind: .chip
        )
        let pollAnchor = ReactionUsersZoomAnchor(
            target: .comment(42),
            reactionValue: 54,
            sourceKind: .pollOption(index: 1)
        )
        XCTAssertNotEqual(chipAnchor.sourceID, pollAnchor.sourceID)

        state.recordPendingZoomAnchor(chipAnchor)
        state.open(commentId: 42, value: 54)
        XCTAssertEqual(state.selection?.zoomAnchor, chipAnchor)

        // 抽屉内切换至另一枚贴贴表情时保留原触发芯片缩放源。
        state.select(value: 79)
        guard let switchedSelection = state.selection else {
            XCTFail("Expected active selection")
            return
        }
        XCTAssertEqual(switchedSelection.reactionValue, 79)
        XCTAssertEqual(switchedSelection.zoomAnchor, chipAnchor)

        let bothActiveProjection = ReactionUsersSheetProjection.resolve(
            reactions: sampleReactions,
            requestedValue: switchedSelection.reactionValue,
            signedInAccount: nil
        )
        XCTAssertEqual(
            bothActiveProjection?.resolvedZoomSourceID(for: switchedSelection),
            chipAnchor.sourceID
        )

        // 若打开期间初始触发的那枚表情计数归零，缩放源自动回落 nil 走默认收起动画。
        let originClearedReactions = [
            sampleReactions[0],
            CommentReactionBo(value: 54, others: [], selected: false),
        ]
        let originClearedProjection = ReactionUsersSheetProjection.resolve(
            reactions: originClearedReactions,
            requestedValue: switchedSelection.reactionValue,
            signedInAccount: nil
        )
        XCTAssertNil(originClearedProjection?.resolvedZoomSourceID(for: switchedSelection))

        // 目标不匹配的待定锚点不得误消费到另一条评论。
        state.recordPendingZoomAnchor(pollAnchor)
        state.open(commentId: 99, value: 54)
        XCTAssertNil(state.selection?.zoomAnchor)
    }
}
