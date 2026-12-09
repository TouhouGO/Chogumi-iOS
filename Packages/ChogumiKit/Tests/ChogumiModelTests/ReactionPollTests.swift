import ChogumiModel
import XCTest

final class ReactionPollTests: XCTestCase {
    private let markerURL = "https://bgm.tv/dev/app/3792"
    private let palette = commonReactions

    func testParseValidPollWithQuestionAndMarkerAnywhere() {
        let source = """
        [list]
        [*]投票：这一话最打动你的部分是？
        [*](bgm38) : 配乐留白
        [*](bgm124) : 魔力反转
        [*][url=\(markerURL)]投票组件[/url]
        [/list]
        """
        let lists = BBCodeParser.interactiveLists(source)
        XCTAssertEqual(lists.count, 1)

        let poll = ReactionPoll.parse(listItems: lists[0].items, palette: palette, markerURL: markerURL)
        XCTAssertEqual(poll?.question, "这一话最打动你的部分是？")
        XCTAssertEqual(poll?.options.count, 2)
        XCTAssertEqual(poll?.options[0], ReactionPoll.Option(reaction: 54, smiley: "bgm38", label: "配乐留白", votable: true))
        XCTAssertEqual(poll?.options[1], ReactionPoll.Option(reaction: 140, smiley: "bgm124", label: "魔力反转", votable: true))
    }

    func testParseDuplicateSmileyAndNonReactionSmileyAreNonVotableWithZeroVotes() {
        let source = """
        [list]
        [*][url=\(markerURL)]投票组件[/url]
        [*](bgm38) : 第一项
        [*](bgm38) : 重复表情项
        [*](bgm24) : 非贴贴表情项
        [*] : 无表情项
        [/list]
        """
        let lists = BBCodeParser.interactiveLists(source)
        let poll = ReactionPoll.parse(listItems: lists[0].items, palette: palette, markerURL: markerURL)
        XCTAssertNotNil(poll)
        XCTAssertNil(poll?.question)
        XCTAssertEqual(poll?.options.count, 4)
        XCTAssertEqual(poll?.options[0].votable, true)
        XCTAssertEqual(poll?.options[1].reaction, nil)
        XCTAssertEqual(poll?.options[1].votable, false)
        XCTAssertEqual(poll?.options[2].reaction, nil)
        XCTAssertEqual(poll?.options[2].votable, false)
        XCTAssertEqual(poll?.options[3].smiley, nil)
        XCTAssertEqual(poll?.options[3].votable, false)
    }

    func testParseRejectsListWithUnrecognizedItemOrWrongMarker() {
        let extraItemSource = """
        [list]
        [*]投票：测试
        [*](bgm38) : 选项一
        [*]这是一条不带冒号的普通条目
        [*][url=\(markerURL)]投票组件[/url]
        [/list]
        """
        let extraLists = BBCodeParser.interactiveLists(extraItemSource)
        XCTAssertNil(ReactionPoll.parse(listItems: extraLists[0].items, palette: palette, markerURL: markerURL))

        let wrongMarkerSource = """
        [list]
        [*](bgm38) : 选项一
        [*][url=https://bgm.tv/dev/app/9999]其他组件[/url]
        [/list]
        """
        let wrongLists = BBCodeParser.interactiveLists(wrongMarkerSource)
        XCTAssertNil(ReactionPoll.parse(listItems: wrongLists[0].items, palette: palette, markerURL: markerURL))
    }

    func testTallyVoteSwitchUnvoteAndShare() {
        let poll = ReactionPoll(
            question: "选哪个",
            options: [
                ReactionPoll.Option(reaction: 54, smiley: "bgm38", label: "甲", votable: true),
                ReactionPoll.Option(reaction: 140, smiley: "bgm124", label: "乙", votable: true),
            ]
        )
        let reactions = [
            CommentReactionBo(
                value: 54,
                others: [ReactionUserBo(id: 1, username: "a", nickname: "A")],
                selected: true
            ),
            CommentReactionBo(
                value: 140,
                others: [
                    ReactionUserBo(id: 2, username: "b", nickname: "B"),
                    ReactionUserBo(id: 3, username: "c", nickname: "C"),
                ],
                selected: false
            ),
        ]
        let tally = poll.tally(from: reactions)
        XCTAssertEqual(tally.counts, [2, 2])
        XCTAssertEqual(tally.total, 4)
        XCTAssertEqual(tally.mine, 54)
        XCTAssertTrue(tally.isMine(poll.options[0]))
        XCTAssertFalse(tally.isMine(poll.options[1]))
        XCTAssertNil(ReactionPoll.voteValue(for: 54, currentMine: 54))
        XCTAssertEqual(ReactionPoll.voteValue(for: 140, currentMine: 54), 140)
        XCTAssertEqual(ReactionPoll.share(count: 2, total: 4), 0.5, accuracy: 0.0001)
        XCTAssertEqual(ReactionPoll.share(count: 0, total: 0), 0.0, accuracy: 0.0001)
    }

    func testDraftJoinAndSplitRoundTripEscapesMarkupAndIgnoresQuotedPoll() {
        let draft = ReactionPollDraft(
            question: "第一行\n第二行",
            options: [
                ReactionPollDraft.Option(reaction: 54, label: "含[*]特殊[/list]标记"),
                ReactionPollDraft.Option(reaction: 140, label: "普通选项"),
            ]
        )
        XCTAssertTrue(draft.isComplete)
        XCTAssertTrue(draft.canAdd(in: palette))

        let joined = ReactionPollDraft.join(
            body: "前面一段正文\n\n",
            draft: draft,
            markerURL: markerURL
        )
        let split = ReactionPollDraft.split(source: joined, palette: palette, markerURL: markerURL)
        XCTAssertEqual(split.body, "前面一段正文")
        XCTAssertEqual(split.poll?.question, "第一行 第二行")
        XCTAssertEqual(split.poll?.options, draft.options)

        let quoted = "[quote]\(draft.toBBCode(markerURL: markerURL))[/quote]"
        let splitQuoted = ReactionPollDraft.split(source: quoted, palette: palette, markerURL: markerURL)
        XCTAssertNil(splitQuoted.poll)
        XCTAssertEqual(splitQuoted.body, quoted)

        let fresh = ReactionPollDraft.makeNew(palette: palette)
        XCTAssertEqual(fresh?.options.count, ReactionPollSpec.minOptions)
        XCTAssertEqual(fresh?.isComplete, false)
        let expanded = fresh?.addingOption(from: palette)
        XCTAssertEqual(expanded?.options.count, 3)
        XCTAssertEqual(Set(expanded?.options.map(\.reaction) ?? []).count, 3)
    }

    func testDraftSplitLeavesMaskedAndContainerWrappedPollsUntouched() {
        let draft = ReactionPollDraft(
            question: "剧透向投票",
            options: [
                ReactionPollDraft.Option(reaction: 54, label: "路线甲"),
                ReactionPollDraft.Option(reaction: 140, label: "路线乙"),
            ]
        )
        let pollBlock = draft.toBBCode(markerURL: markerURL)
        let masked = "前文提示\n[mask]\(pollBlock)[/mask]"
        let splitMasked = ReactionPollDraft.split(source: masked, palette: palette, markerURL: markerURL)
        XCTAssertNil(splitMasked.poll)
        XCTAssertEqual(splitMasked.body, masked)

        let centered = "[center]\(pollBlock)[/center]"
        let splitCentered = ReactionPollDraft.split(source: centered, palette: palette, markerURL: markerURL)
        XCTAssertNil(splitCentered.poll)
        XCTAssertEqual(splitCentered.body, centered)

        let bolded = "[b]\(pollBlock)[/b]"
        let splitBolded = ReactionPollDraft.split(source: bolded, palette: palette, markerURL: markerURL)
        XCTAssertNil(splitBolded.poll)
        XCTAssertEqual(splitBolded.body, bolded)
    }
}
