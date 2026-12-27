import ChogumiModel
import XCTest

final class DollarsChatTests: XCTestCase {
    private func row(_ time: Int64, _ uid: Int = 7, text: String = "同一个人") -> DollarsMessage {
        DollarsMessage(id: String(time), uid: uid, nickname: "作者", avatar: nil,
                       timestamp: time, body: text, mine: false, roomID: time)
    }

    func testMentionsKeepSeparateUIDsForIdenticalNamesAcrossDraftRestore() throws {
        var notes = DollarsNotes()
        notes.draft = "你好 @作"
        notes.insertMention(row(1, 7))
        notes.insertMention(row(2, 8))
        notes.insertMention(row(3, 7))
        let saved = try JSONDecoder().decode(DollarsNotes.self, from: JSONEncoder().encode(notes))
        XCTAssertEqual(saved.wire(attachment: nil, connected: true),
                       "你好 [user=7]作者[/user] [user=8]作者[/user] [user=7]作者[/user]")
        XCTAssertEqual(saved.wire(attachment: nil, connected: false), "你好 @作者 @作者 @作者")
    }

    func testMentionAliasSurvivesEditingWithoutRetargetingLegacyDraft() throws {
        let data = Data(#"{"draft":"@作者 ","mentions":{"作者":7}}"#.utf8)
        var notes = try JSONDecoder().decode(DollarsNotes.self, from: data)
        notes.insertMention(row(1, 8))
        XCTAssertEqual(notes.draft, "@作者 @作者（#8） ")
        notes.draft.removeFirst("@作者 ".count)
        notes.draft += "你好"
        let wire = notes.wire(attachment: nil, connected: true)
        XCTAssertEqual(wire, "[user=8]作者[/user] 你好")
        _ = try notes.stage(wire, clearDraft: true) { _ in }
        notes.insertMention(row(1, 8))
        XCTAssertEqual(notes.draft, "@作者 ")
        XCTAssertEqual(notes.wire(attachment: nil, connected: true), "[user=8]作者[/user]")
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

    func testEditMigratesNestedReturnAnchorsAndLastMessage() {
        var trail = DollarsTrail()
        trail.push([.init(id: "原始", shift: 20)], latest: "末条")
        trail.push([.init(id: "原始", shift: 45, height: 110)], latest: nil)
        trail.remap(["原始": "修改", "末条": "新末条"])
        let expected = DollarsTrail.Anchor(id: "修改", shift: 45, height: 110)
        XCTAssertEqual(trail.pop(available: ["修改"], latest: "新末条"), .anchor(expected))
        XCTAssertEqual(expected.alignment(in: 200), 0.5)
        XCTAssertEqual(expected.alignment(in: 110), 0)
        XCTAssertEqual(expected.alignment(in: 130), 1)
        XCTAssertTrue(trail.returnsToLatest("新末条"))
    }

    func testStageFailureKeepsDraftAndReplyAndDoesNotPublishPending() {
        struct WriteFailed: Error {}
        var notes = DollarsNotes()
        notes.draft = "我的草稿"
        notes.reply = 7
        let before = notes
        XCTAssertThrowsError(try notes.stage("发言", clearDraft: true) { _ in throw WriteFailed() })
        XCTAssertEqual(notes, before)
        XCTAssertTrue(notes.outbox.isEmpty)
    }

    func testStageAndLateReceiptPreserveNextDraftAndRetryDoesNotClearIt() throws {
        var notes = DollarsNotes()
        notes.insertMention(row(1, 8))
        notes.draft = "同文"
        notes.reply = 7
        notes.masked = true
        let wire = notes.wire(attachment: nil, connected: true)
        let id = try notes.stage(wire, clearDraft: true) { value in
            XCTAssertEqual(value.outbox.first?.wire, wire)
            XCTAssertEqual(value.outbox.first?.replyTo, 7)
            XCTAssertEqual(value.outbox.first?.preview, "[剧透内容已隐藏]")
            XCTAssertNil(value.reply)
            XCTAssertTrue(value.draft.isEmpty && !value.masked && value.mentions.isEmpty)
        }
        notes.draft = "同文"
        notes.reply = 20
        XCTAssertEqual(try notes.prepare(id, history: .init()) { _ in }, wire)
        notes.reject(id)
        XCTAssertTrue(try XCTUnwrap(notes.outbox.first).canRetry)
        XCTAssertEqual(try notes.prepare(id, history: .init()) { _ in }, wire)
        XCTAssertNil(try notes.prepare(id, history: .init()) { _ in XCTFail("不能重复提交") })
        notes.reconcile(DollarsHistory().merging([own(wire, 22)]))
        XCTAssertEqual(notes.draft, "同文")
        XCTAssertEqual(notes.reply, 20)
        XCTAssertTrue(notes.outbox.isEmpty)
    }

    private func own(_ text: String, _ number: Int64) -> DollarsMessage {
        DollarsMessage(id: "m\(number)", uid: 1, nickname: "我", avatar: nil, timestamp: 100,
                       body: text, mine: true, roomID: number)
    }

    private func restored(_ notes: DollarsNotes) throws -> DollarsNotes {
        try JSONDecoder().decode(DollarsNotes.self, from: JSONEncoder().encode(notes))
    }

    func testIdenticalPostsCanOnlyClaimOneEchoAcrossRestarts() throws {
        var notes = DollarsNotes()
        let previous = DollarsHistory().merging([own("同文", 1)])
        let first = try notes.stage("同文", clearDraft: true) { _ in }
        let second = try notes.stage("同文", clearDraft: true) { _ in }
        XCTAssertNotEqual(first, second)
        for id in [first, second] {
            XCTAssertEqual(try notes.prepare(id, history: previous) { _ in }, "同文")
        }
        let next = previous.merging([own("同文", 2)])
        notes.reconcile(next)
        notes = try restored(notes)
        notes.reconcile(next)
        XCTAssertEqual(notes.outbox.map(\.id), [second])
        XCTAssertFalse(try XCTUnwrap(notes.outbox.first).canRetry)
        notes.reconcile(next.merging([own("同文", 3)]))
        XCTAssertTrue(notes.outbox.isEmpty)
    }

    func testPrepareUsesLatestHistoryAndNeverSubmitsOnStorageFailure() throws {
        struct WriteFailed: Error {}
        var notes = DollarsNotes()
        notes.draft = "上传时又写了一条"
        let first = try notes.stage("同文", clearDraft: false) { _ in }
        let second = try notes.stage("同文", clearDraft: false) { _ in }
        let history = DollarsHistory().merging([own("同文", 1)])
        XCTAssertThrowsError(try notes.prepare(first, history: .init()) { _ in throw WriteFailed() })
        XCTAssertTrue(notes.outbox.allSatisfy(\.canRetry))
        XCTAssertEqual(try notes.prepare(first, history: .init()) { _ in }, "同文")
        notes.reconcile(history)
        XCTAssertEqual(try notes.prepare(second, history: history) { _ in }, "同文")
        notes.reconcile(history)
        XCTAssertEqual(notes.outbox.map(\.id), [second])
        notes.dismiss(second)
        XCTAssertTrue(notes.outbox.isEmpty)
        XCTAssertEqual(notes.draft, "上传时又写了一条")
    }

    func testLegacyReceiptAndRejectionKeepTheirMeaningBeforePaging() throws {
        let old = Data(#"{"pending":"同文","seen":[],"rejected":false,"saved":["收藏"],"draft":"下一句","alerts":2}"#.utf8)
        var notes = try JSONDecoder().decode(DollarsNotes.self, from: old)
        let previous = DollarsHistory().merging([own("另一条", 12)])
        notes.beforePaging(previous)
        notes = try restored(notes)
        let page = previous.merging([own("同文", 11)], older: true)
        notes.reconcile(page)
        XCTAssertFalse(try XCTUnwrap(notes.outbox.first).canRetry)
        XCTAssertEqual(notes.draft, "下一句")
        XCTAssertEqual(notes.alerts, 2)
        XCTAssertEqual(notes.saved, ["收藏"])
        notes.reconcile(page.merging([own("同文", 13)]))
        XCTAssertTrue(notes.outbox.isEmpty)
        let rejected = Data(#"{"pending":"同文","rejected":true}"#.utf8)
        notes = try JSONDecoder().decode(DollarsNotes.self, from: rejected)
        notes.beforePaging(previous)
        notes.reconcile(page)
        XCTAssertTrue(try XCTUnwrap(notes.outbox.first).canRetry)
        XCTAssertEqual(try restored(notes), notes)
    }

    func testMentionsShareOriginUntilAnotherJumpAndNewMessagesRestoreLatestAction() {
        var trail = DollarsTrail()
        trail.push([.init(id: "出发点", shift: 25)], latest: "最新", mention: true)
        trail.push([.init(id: "提及一", shift: 90)], latest: nil, mention: true)
        XCTAssertEqual(trail.depth, 1)
        XCTAssertTrue(trail.returnsToLatest("最新"))
        XCTAssertFalse(trail.returnsToLatest("新发言"))
        trail.push([.init(id: "提及二", shift: 40)], latest: nil)
        XCTAssertFalse(trail.returnsToLatest("最新"))
        XCTAssertEqual(trail.pop(available: ["提及二", "出发点"], latest: "新发言"), .anchor(.init(id: "提及二", shift: 40)))
        XCTAssertEqual(trail.pop(available: ["出发点"], latest: "新发言"), .anchor(.init(id: "出发点", shift: 25)))
        XCTAssertFalse(trail.returnsToLatest(nil))
    }

    func testUnreadMentionsKeepOrderAndExcludeSelfVisitedAndMuted() {
        let rows = [row(1), row(2), own("我", 3), row(4), row(5)]
        let read = rows[0].id
        let all = DollarsUnread(rows: rows, read: read, alerts: 0, visited: []) { $0.timestamp != 4 }
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all.mentions, [rows[1], rows[4]])
        let next = DollarsUnread(rows: rows, read: read, alerts: 1, visited: [rows[1].id]) { $0.timestamp != 4 }
        XCTAssertEqual(next.count, 0)
        XCTAssertEqual(next.mentions, [rows[4]])
        let muted = DollarsUnread(rows: rows, read: read, alerts: 2, visited: []) { _ in true }
        XCTAssertTrue(muted.mentions.isEmpty)
        XCTAssertEqual(muted.count, 0)
    }
}
