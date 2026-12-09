import ChogumiModel
import Foundation
import XCTest

final class UserAndTimelineModelsTests: XCTestCase {
    func testProfileChangeNormalizationAndLandingChecks() {
        let nick = ProfileChange.nickname("  Alice  ").normalized()
        XCTAssertEqual(nick, .nickname("Alice"))
        XCTAssertTrue(nick.landedIn(after: UserBo(id: 1, username: "u", nickname: "Alice"), avatarBefore: nil))
        XCTAssertFalse(nick.landedIn(after: UserBo(id: 1, username: "u", nickname: "Bob"), avatarBefore: nil))

        let sign = ProfileChange.sign("  hello world \n ").normalized()
        XCTAssertEqual(sign, .sign("hello world"))
        XCTAssertTrue(sign.landedIn(after: UserBo(id: 1, username: "u", nickname: "A", sign: "hello world"), avatarBefore: nil))

        let bio = ProfileChange.bio("  line1\r\nline2  \r\n").normalized()
        XCTAssertEqual(bio, .bio("line1\nline2"))
        XCTAssertTrue(bio.landedIn(after: UserBo(id: 1, username: "u", nickname: "A", bio: "line1\r\nline2"), avatarBefore: nil))
        XCTAssertFalse(bio.landedIn(after: UserBo(id: 1, username: "u", nickname: "A", bio: "other"), avatarBefore: nil))

        let avatar = ProfileChange.avatar(Data([0xFF, 0xD8, 0xFF]))
        XCTAssertTrue(
            avatar.landedIn(
                after: UserBo(id: 1, username: "u", nickname: "A", avatarLarge: "https://lain/new.jpg"),
                avatarBefore: "https://lain/old.jpg"
            )
        )
        XCTAssertFalse(
            avatar.landedIn(
                after: UserBo(id: 1, username: "u", nickname: "A", avatarLarge: "https://lain/old.jpg"),
                avatarBefore: "https://lain/old.jpg"
            )
        )
        XCTAssertFalse(
            avatar.landedIn(
                after: UserBo(id: 1, username: "u", nickname: "A", avatarLarge: ""),
                avatarBefore: nil
            )
        )
    }

    func testFriendsBlockedUsersThreadFilteringAndLoadGating() {
        let friends = Friends(ids: [10, 20])
        XCTAssertTrue(friends.includes(10))
        XCTAssertFalse(friends.includes(99))
        XCTAssertFalse(friends.includes(nil))

        let blocked = BlockedUsers(ids: [2, 5])
        XCTAssertTrue(blocked.hides(2))
        XCTAssertFalse(blocked.hides(3))
        XCTAssertFalse(blocked.hides(nil))

        let anchor = CommentItemBo(
            id: 100, mainId: 1, relatedId: 0, creatorId: 3,
            creatorNickname: "A", creatorUsername: "a", creatorAvatar: nil, content: "hi", createdAtMillis: 1, state: .normal
        )
        let blockedReply = CommentItemBo(
            id: 101, mainId: 1, relatedId: 100, creatorId: 2,
            creatorNickname: "B", creatorUsername: "b", creatorAvatar: nil, content: "bad", createdAtMillis: 2, state: .normal
        )
        let okReply = CommentItemBo(
            id: 102, mainId: 1, relatedId: 100, creatorId: 4,
            creatorNickname: "C", creatorUsername: "c", creatorAvatar: nil, content: "ok", createdAtMillis: 3, state: .normal
        )
        let thread = CommentThreadBo(anchor: anchor, replies: [blockedReply, okReply])
        XCTAssertEqual(thread.visibleThread(blocked: blocked)?.replies.map(\.id), [102])
        XCTAssertEqual(thread.withoutBlockedReplies(blocked: blocked).replies.map(\.id), [102])

        let blockedAnchorThread = CommentThreadBo(anchor: blockedReply, replies: [okReply])
        XCTAssertNil(blockedAnchorThread.visibleThread(blocked: blocked))

        let readyLoad: Load<String> = .ready("ok", fromCache: false)
        XCTAssertEqual(readyLoad.shownUnder(blocked: nil), .pending)
        XCTAssertEqual(readyLoad.shownUnder(blocked: BlockedUsers.none), readyLoad)
        let failedLoad: Load<String> = .failed(.offline)
        XCTAssertEqual(failedLoad.shownUnder(blocked: nil), failedLoad)
    }

    func testFloorReportTargetAndBlogOpeningPost() {
        XCTAssertEqual(UserReportReason.allCases.map(\.rawValue), [1, 2, 3, 4, 5, 6, 7, 8, 9, 99])
        XCTAssertEqual(userReportTargetOf(userId: 77), ReportTarget(type: .user, id: 77))
        XCTAssertEqual(
            floorReportTargetOf(surface: .topic(type: .group, topicId: 10), postId: 20, isPost: true),
            ReportTarget(type: .groupTopic, id: 10)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .topic(type: .group, topicId: 10), postId: 20, isPost: false),
            ReportTarget(type: .groupReply, id: 20)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .topic(type: .subject, topicId: 11), postId: 21, isPost: true),
            ReportTarget(type: .subjectTopic, id: 11)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .topic(type: .subject, topicId: 11), postId: 21, isPost: false),
            ReportTarget(type: .subjectReply, id: 21)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .blog(blogId: 12), postId: 22, isPost: true),
            ReportTarget(type: .blog, id: 12)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .blog(blogId: 12), postId: 22, isPost: false),
            ReportTarget(type: .blogReply, id: 22)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .episode(episodeId: 13), postId: 23, isPost: false),
            ReportTarget(type: .episodeReply, id: 23)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .mono(type: .character, id: 14), postId: 24, isPost: false),
            ReportTarget(type: .characterReply, id: 24)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .mono(type: .person, id: 15), postId: 25, isPost: false),
            ReportTarget(type: .personReply, id: 25)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .index(indexId: 16), postId: 26, isPost: false),
            ReportTarget(type: .indexReply, id: 26)
        )
        XCTAssertEqual(
            floorReportTargetOf(surface: .timeline(timelineId: 17), postId: 27, isPost: false),
            ReportTarget(type: .timelineReply, id: 27)
        )
        XCTAssertNil(floorReportTargetOf(surface: .subjectComments(subjectId: 18), postId: 28, isPost: false))

        let blog = BlogDetailsBo(
            id: 500,
            title: "长评",
            content: "[b]正文[/b]",
            replies: 3,
            createdAtMillis: 1_700_000_000_000,
            author: UserBo(id: 9, username: "alice", nickname: "Alice", sign: "hi"),
            isOwn: true
        )
        let opening = blog.openingPost()
        XCTAssertEqual(opening.anchor.id, -500)
        XCTAssertEqual(opening.anchor.mainId, 500)
        XCTAssertEqual(opening.anchor.creatorId, 9)
        XCTAssertEqual(opening.anchor.content, "[b]正文[/b]")
        XCTAssertTrue(opening.anchor.isOwn)
    }

    func testTimelineModelsCategoriesSegmentsPalettesAndReactionsOrder() {
        XCTAssertTrue(TimelineMode.friends.onlyFriends)
        XCTAssertFalse(TimelineMode.all.onlyFriends)
        XCTAssertFalse(TimelineMode.user.onlyFriends)
        XCTAssertEqual(timelineCategoryOf(5), .status)
        XCTAssertNil(timelineCategoryOf(99))

        XCTAssertTrue(TimelineSegmentBo.progressBatch(epsTotal: "12", epsUpdate: 0, volsTotal: "0", volsUpdate: nil).hasNoProgress)
        XCTAssertFalse(TimelineSegmentBo.progressBatch(epsTotal: "12", epsUpdate: 1, volsTotal: "0", volsUpdate: nil).hasNoProgress)

        XCTAssertEqual(TimelineReactionTarget.status.palette, commonReactions)
        XCTAssertEqual(
            TimelineReactionTarget.collect(subjectId: 1, collectId: 2).palette,
            reactionsOf(surface: .subjectComments(subjectId: 1))
        )

        let u1 = ReactionUserBo(id: 1, username: "u1", nickname: "U1")
        let u2 = ReactionUserBo(id: 2, username: "u2", nickname: "U2")
        let u3 = ReactionUserBo(id: 3, username: "u3", nickname: "U3")
        let u4 = ReactionUserBo(id: 4, username: "u4", nickname: "U4")
        let item = TimelineItemBo(
            id: 1,
            uid: 2,
            user: nil,
            cat: 5,
            type: 0,
            createdAtMillis: 0,
            text: "hi",
            reactions: [
                CommentReactionBo(value: 1, others: [], selected: false),
                CommentReactionBo(value: 2, others: [u1, u2, u3], selected: false),
                CommentReactionBo(value: 3, others: [u1, u2, u3, u4], selected: true),
                CommentReactionBo(value: 4, others: [u1, u2, u3], selected: false),
            ]
        )
        XCTAssertEqual(reactionsShownOf(item).map(\.value), [3, 2, 4])
        XCTAssertEqual(userKeyOf(username: "  alice ", uid: 99), "alice")
        XCTAssertEqual(userKeyOf(username: "   ", uid: 99), "99")
    }
}
