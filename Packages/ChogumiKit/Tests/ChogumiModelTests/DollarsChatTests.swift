import ChogumiModel
import XCTest

final class DollarsChatTests: XCTestCase {
    private func row(_ time: Int64, _ uid: Int = 7, text: String = "同一个人") -> DollarsMessage {
        DollarsMessage(id: String(time), uid: uid, nickname: "作者", avatar: nil,
                       timestamp: time, body: text, mine: false, roomID: time)
    }

    func testGroupStopsAtDayUnreadUnknownUserAndThreeMinuteGap() {
        let rows = [row(86_399), row(86_400), row(86_580), row(86_761), row(86_762), row(86_763, 0), row(86_764, 0)]
        let lines = DollarsLine.group(rows, firstUnread: rows[4].id, zone: .gmt)
        XCTAssertEqual(lines.map(\.starts), [true, true, false, true, true, true, true])
        XCTAssertEqual(lines.map(\.ends), [true, false, true, true, true, true, true])
        XCTAssertEqual(lines.filter(\.newDay).map(\.id), [rows[0].id, rows[1].id])
        XCTAssertTrue(DollarsLine.group([], firstUnread: nil, zone: .gmt).isEmpty)
    }

    func testOnlyStripWholeMessageMaskAndTrailingSubjectLink() {
        let secret = row(1, text: "[mask]不能泄露[/mask]")
        XCTAssertEqual(secret.chatText, "不能泄露")
        XCTAssertTrue(secret.wholeMask)
        XCTAssertFalse(secret.preview.contains("不能泄露"))
        let mixed = row(2, text: "[mask]甲[/mask]明文[mask]乙[/mask]")
        XCTAssertFalse(mixed.wholeMask)
        XCTAssertEqual(mixed.chatText, mixed.content)
        XCTAssertEqual(row(3, text: "明天见 https://bgm.tv/subject/12").chatText, "明天见")
        XCTAssertEqual(row(4, text: "https://bgm.tv/subject/12 介绍").chatText, "https://bgm.tv/subject/12 介绍")
    }

    func testNestedReturnRestoresAnchorAndFallsBackToVisibleNeighbour() {
        var trail = DollarsTrail()
        trail.push([.init(id: "起点", shift: 61)], latest: "末条")
        trail.push([.init(id: "中间", shift: 13), .init(id: "旁边", shift: 85)], latest: nil)
        XCTAssertEqual(trail.depth, 2)
        XCTAssertEqual(trail.pop(available: ["起点", "旁边"], latest: "末条"), .anchor(.init(id: "旁边", shift: 85)))
        XCTAssertEqual(trail.pop(available: ["起点", "末条", "新消息"], latest: "新消息"), .anchor(.init(id: "起点", shift: 61)))
        XCTAssertNil(trail.pop(available: [], latest: nil))
        trail.push([.init(id: "起点", shift: 33)], latest: "末条")
        XCTAssertEqual(trail.pop(available: ["起点", "末条"], latest: "末条"), .bottom)
    }

    func testReturnDiscardsGoneRowsAndLimitsStack() {
        var trail = DollarsTrail()
        for i in 1...40 { trail.push([.init(id: String(i), shift: 0)], latest: nil) }
        trail.push([.init(id: "40", shift: 0)], latest: nil)
        XCTAssertEqual(trail.depth, 32)
        XCTAssertEqual(trail.source, "40")
        XCTAssertEqual(trail.pop(available: ["9"], latest: nil), .anchor(.init(id: "9", shift: 0)))
        XCTAssertEqual(trail.depth, 0)
    }

    func testStageFailureKeepsDraftAndReplyAndDoesNotPublishPending() {
        struct WriteFailed: Error {}
        var notes = DollarsNotes()
        notes.draft = "我的草稿"
        notes.reply = 7
        let before = notes
        XCTAssertThrowsError(try notes.stage("发言", seen: [], clearDraft: true) { _ in throw WriteFailed() })
        XCTAssertEqual(notes, before)
        XCTAssertNil(notes.pending)
    }

    func testStageAndLateReceiptPreserveNextDraftAndRetryDoesNotClearIt() throws {
        var notes = DollarsNotes()
        notes.draft = "同文"
        notes.reply = 7
        notes.mentions["昵称"] = 8
        notes.masked = true
        let wire = notes.wire(attachment: nil, connected: true)
        try notes.stage(wire, seen: ["a"], clearDraft: true) { value in
            XCTAssertEqual(value.pending, wire)
            XCTAssertNil(value.reply)
            XCTAssertTrue(value.draft.isEmpty && !value.masked && value.mentions.isEmpty)
        }
        notes.draft = "同文"
        notes.reply = 20
        notes.rejected = true
        try notes.stage(wire, seen: ["a"], clearDraft: false) { _ in }
        notes.clearReceipt()
        XCTAssertEqual(notes.draft, "同文")
        XCTAssertEqual(notes.reply, 20)
        XCTAssertNil(notes.pending)
        XCTAssertFalse(notes.rejected)
        XCTAssertEqual(try JSONDecoder().decode(DollarsNotes.self, from: JSONEncoder().encode(notes)), notes)
    }
}
