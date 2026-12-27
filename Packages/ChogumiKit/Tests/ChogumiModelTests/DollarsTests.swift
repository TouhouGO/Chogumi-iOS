import ChogumiModel
import XCTest

final class DollarsTests: XCTestCase {
    func testIdenticalOriginalsKeepBothRoomTargetsThroughReplayAndRemoval() throws {
        let site = message("同文", at: 100)
        let first = message("同文", at: 100, roomID: 7)
        let second = message("同文", at: 100, roomID: 8)
        let baseline = DollarsHistory().merging([site, first])
        let batch = [first, second]
        let incoming = baseline.merging([second])
        XCTAssertTrue(incoming.confirms(previous: baseline, text: "同文"))
        for history in [incoming, DollarsHistory().merging(batch), DollarsHistory().merging([second, site, first])] {
            XCTAssertEqual(history.messages.count, 2)
            XCTAssertEqual(Set(history.messages.map(\.id)).count, 2)
            XCTAssertEqual(history.resolve(7)?.body, "同文")
            XCTAssertEqual(history.resolve(8)?.body, "同文")
            XCTAssertEqual(history.merging([second, first, site, site]), history)
            let edited = try XCTUnwrap(first.revision("修改", viewer: 42))
            let afterEdit = history.merging([edited, second, site])
            XCTAssertEqual(afterEdit.resolve(7), edited)
            XCTAssertEqual(afterEdit.resolve(8)?.id, history.resolve(8)?.id)
            XCTAssertEqual(afterEdit.messages.count, 2)
            let gone = try XCTUnwrap(second.revision(nil, viewer: 42))
            let afterRemoval = afterEdit.merging([gone, site])
            XCTAssertNil(afterRemoval.resolve(8))
            XCTAssertEqual(afterRemoval.messages.filter { !$0.removed }, [edited])
        }
    }

    func testEditMatchingAnotherMessageInTheSameSecondKeepsBothTargetsDistinct() throws {
        let first = message("甲", at: 100, roomID: 7)
        let second = message("乙", at: 100, roomID: 8)
        let edited = try XCTUnwrap(first.revision("乙", viewer: 42))
        let batch = [message("甲", at: 100), message("乙", at: 100)]
        let known = DollarsHistory().merging([first, second]).merging([edited]).merging(batch)
        let fresh = DollarsHistory().merging([edited, second]).merging(batch)
        for history in [known, fresh] {
            XCTAssertEqual(history.messages.count, 2)
            XCTAssertEqual(Set(history.messages.map(\.id)).count, 2)
            XCTAssertEqual(history.resolve(7), edited)
            XCTAssertEqual(history.resolve(8), second)
        }
    }

    func testRestoringOriginalTextKeepsUnrelatedSiteMessageInTheSameSecond() throws {
        let first = message("甲", at: 100, roomID: 7)
        let other = message("乙", at: 100)
        let edited = try XCTUnwrap(first.revision("修改", viewer: 42))
        let restored = try XCTUnwrap(edited.revision(first.body, viewer: 42))
        let history = DollarsHistory().merging([first, other]).merging([edited]).merging([restored])
        XCTAssertEqual(history.merging([message("甲", at: 100), other]).messages, [restored, other])
        let removed = try XCTUnwrap(restored.revision(nil, viewer: 42))
        XCTAssertEqual(history.merging([removed]).merging([message("甲", at: 100), other]).messages, [removed, other])
    }

    func testFirstSnapshotAlreadyEditedCannotTeachUsTheOriginalText() throws {
        let site = message("原文", at: 100)
        let other = message("另一条", at: 100, roomID: 8)
        let first = try XCTUnwrap(message("原文", at: 100, roomID: 7).revision("修改", viewer: 42))
        let history = DollarsHistory().merging([first, other]).merging([site])
        for content: String? in ["再改", nil] {
            let updated = try XCTUnwrap(first.revision(content, viewer: 42))
            let next = history.merging([updated]).merging([site])
            XCTAssertEqual(next.messages, [updated, other])
            XCTAssertEqual(next.resolve(7), content == nil ? nil : updated)
        }
    }

    func testRevisionRequiresOwnLiveRecordAndKeepsQuoteDraftAndReadingPosition() throws {
        let old = message("[quote=12][/quote]旧", at: 99, roomID: 15)
        XCTAssertNil(old.revision("", viewer: 42))
        XCTAssertNil(old.revision(" 旧 ", viewer: 42))
        XCTAssertNil(old.revision(nil, viewer: 7))
        XCTAssertNil(message("原站", at: 99).revision(nil, viewer: 42))
        XCTAssertNil(message("其他人", at: 99, mine: false, roomID: 15).revision("嗯", viewer: 7))
        let new = try XCTUnwrap(old.revision(" 新\n", viewer: 42))
        XCTAssertEqual(new.body, "[quote=12][/quote]新")
        XCTAssertTrue(new.edited)
        XCTAssertEqual(new.replyTo, 12)
        var notes = DollarsNotes()
        notes.draft = "另一条消息"
        notes.saved = [old.id]
        notes.read = old.id
        notes.anchor = old.id
        notes.reply = old.roomID
        notes.applyRevision(from: old, to: new)
        XCTAssertEqual(notes.saved, [new.id])
        XCTAssertEqual(notes.read, new.id)
        XCTAssertEqual(notes.anchor, new.id)
        XCTAssertEqual(notes.reply, old.roomID)
        let gone = try XCTUnwrap(new.revision(nil, viewer: 42))
        XCTAssertNil(gone.revision("重发", viewer: 42))
        XCTAssertFalse(gone.edited)
        XCTAssertEqual(gone.body, "")
        notes.applyRevision(from: new, to: gone)
        XCTAssertNil(notes.read)
        XCTAssertNil(notes.anchor)
        XCTAssertNil(notes.reply)
        XCTAssertTrue(notes.saved.isEmpty)
        XCTAssertEqual(notes.draft, "另一条消息")
        notes.reply = old.roomID
        notes.applyRevision(from: nil, to: gone)
        XCTAssertNil(notes.reply)
        XCTAssertEqual(notes.draft, "另一条消息")
    }

    func testPresenceIsExplicitAndClearedOnDisconnect() throws {
        let decoder = JSONDecoder()
        var notes = try decoder.decode(DollarsNotes.self, from: Data(#"{"enhanced":true}"#.utf8))
        XCTAssertFalse(notes.sharePresence)
        notes.sharePresence = true
        XCTAssertTrue(try decoder.decode(DollarsNotes.self, from: JSONEncoder().encode(notes)).sharePresence)
        notes.enhanced = false
        notes.enhanced = true
        XCTAssertFalse(notes.sharePresence)
        XCTAssertFalse(try decoder.decode(DollarsNotes.self, from: Data(#"{"enhanced":false,"sharePresence":true}"#.utf8)).sharePresence)
    }

    func testEditingThenDeletingHidesOriginalWithoutHidingAnotherPost() {
        let site = message("原文", at: 100)
        let sameSecond = message("另一条", at: 100)
        let first = message("原文", at: 100, roomID: 7)
        let edited = message("修改", at: 100, roomID: 7)
        let gone = message("", at: 100, roomID: 7, removed: true)
        let history = DollarsHistory().merging([first, sameSecond]).merging([edited])
        XCTAssertEqual(history.merging([site, sameSecond]).messages, [edited, sameSecond])
        XCTAssertEqual(history.merging([gone]).merging([site, sameSecond]).messages, [gone, sameSecond])
    }

    func testDroppedOldestMessageReopensPagingButAnOverlapDoesNot() {
        let batch = (1...500).map { message("消息", at: Int64($0), roomID: Int64($0)) }
        var history = DollarsHistory().merging(batch)
        history.oldestReached = true
        XCTAssertTrue(history.merging([batch[0]]).oldestReached)
        let moved = history.merging([message("下一条", at: 501, roomID: 501)])
        XCTAssertFalse(moved.oldestReached)
        XCTAssertEqual(moved.merging([batch[0]], older: true).messages.first, batch[0])
    }

    func testDeletionSuppressesAnUnmappedSiteCopyAndReplay() {
        let site = message("已删除", at: 100)
        let other = message("已删除", at: 100, mine: false)
        let gone = message("", at: 100, roomID: 7, removed: true)
        let next = DollarsHistory().merging([site, other]).merging([gone])
        XCTAssertEqual(next.messages.filter { !$0.removed }, [other])
        XCTAssertEqual(next.merging([site, other]), next)
        XCTAssertNil(next.resolve(7))
        XCTAssertEqual(next.cursor, 7)
    }

    func testMappedDeletionKeepsTheOtherPostAtTheSameSecond() {
        let site = message("甲", at: 100)
        let second = message("乙", at: 100)
        let gone = message("", at: 100, roomID: 7, removed: true)
        let first = DollarsHistory().merging([message("甲", at: 100, roomID: 7), second]).merging([gone, gone])
        let replayed = first.merging([site, second])
        XCTAssertEqual(replayed.messages.filter { !$0.removed }, [second])
        XCTAssertEqual(first, replayed)
        let both = replayed.merging([message("乙", at: 100, roomID: 8), message("", at: 100, roomID: 8, removed: true)])
        XCTAssertTrue(both.merging([site, second]).messages.allSatisfy(\.removed))
        XCTAssertEqual(both.cursor, 8)
    }

    func testComponentIdentityDoesNotReplaceAnotherPostInSameSecond() {
        let a = message("早", at: 100)
        let b = message("晚", at: 100)
        let mapped = DollarsMessage(id: "reused", uid: 42, nickname: "昵称", avatar: nil, timestamp: 100, body: "早", mine: true, roomID: 42)
        let room = DollarsHistory().merging([a, b]).merging([mapped, mapped])
        XCTAssertEqual(room.messages, [mapped, b])
        XCTAssertEqual(message("[user=42]小野[/user] 你好", at: 1).preview, "@小野 你好")
        XCTAssertEqual(room.resolve(42), mapped)
        XCTAssertEqual(message("听听\n[audio]https://up.ry.mk/test.m4a[/audio]", at: 3).displayBody, "听听")
        XCTAssertNil(message("[mask][audio]https://up.ry.mk/test.m4a[/audio][/mask]", at: 3).audioURL)
        XCTAssertEqual(message("[user=42]甲[/user] [quote=7][/quote]早", at: 1).preview, "@甲 早")
        XCTAssertNil(room.resolve(100))
        XCTAssertEqual(DollarsHistory.resume(in: room.messages, anchor: a.id, read: b.id), a.id)
        XCTAssertEqual(DollarsHistory.resume(in: room.messages, anchor: "expired", read: a.id), b.id)
        XCTAssertNil(DollarsHistory.resume(in: room.messages, anchor: nil, read: b.id))
        XCTAssertEqual(message("[mask]秘密[/mask]", at: 1).preview, "[剧透内容已隐藏]")
    }

    private func message(_ body: String, at stamp: Int64, mine: Bool = true, roomID: Int64? = nil, removed: Bool = false) -> DollarsMessage {
        DollarsMessage(id: "reused", uid: mine ? 42 : 7, nickname: "昵称", avatar: nil, timestamp: stamp, body: body, mine: mine, roomID: roomID, removed: removed)
    }

    func testAvatarUsesUIDForProfileAndNicknameForMentions() {
        let author = message("你好", at: 10, mine: false)
        XCTAssertEqual(author.userKey, "7")
        XCTAssertEqual(author.appendingMention(to: ""), "@昵称 ")
        XCTAssertEqual(author.appendingMention(to: "你好"), "你好 @昵称 ")
        XCTAssertEqual(author.appendingMention(to: "你好\n"), "你好\n@昵称 ")
    }

    func testZeroUIDHasNoProfileAndParticipatesInHistory() {
        let bot = DollarsMessage(
            id: "bot_1", uid: 0, nickname: "Bangumi娘", avatar: nil, timestamp: 101, body: "通知", mine: false
        )
        let previous = DollarsHistory().merging([message("前", at: 100)])
        let next = previous.merging([bot, bot])
        XCTAssertTrue(bot.userKey.isEmpty)
        XCTAssertEqual(bot.name, "Bangumi娘")
        XCTAssertEqual(next.messages.count, 2)
        XCTAssertEqual(next.since, 100)
        XCTAssertFalse(next.confirms(previous: previous, text: "通知"))
    }

    func testSameSecondOverlapAndConfirmation() {
        let old = message("旧", at: 100)
        let previous = DollarsHistory().merging([old])
        let next = previous.merging([old, message("新", at: 100), message("旧", at: 100, mine: false)])
        XCTAssertEqual(next.since, 99)
        XCTAssertEqual(next.messages.map(\.body), ["旧", "新", "旧"])
        XCTAssertEqual(next.merging(next.messages), next)
        XCTAssertTrue(next.confirms(previous: previous, text: "新"))
        XCTAssertFalse(next.confirms(previous: previous, text: "旧"))
    }

    func testChronologicalBound() {
        let recent = DollarsHistory().merging((1...601).reversed().map { message("同文", at: Int64($0)) })
        XCTAssertEqual(recent.messages.count, 500)
        XCTAssertEqual(recent.messages.first?.timestamp, 102)
        XCTAssertEqual(recent.since, 600)
    }

    func testPagingIntoAnOlderCopyIsNotAcknowledgement() {
        let previous = DollarsHistory().merging([message("刚才", at: 105, roomID: 9)])
        let older = previous.merging([message("同文", at: 100, roomID: 7), message("同秒", at: 105, roomID: 8)], older: true)
        XCTAssertFalse(older.confirms(previous: previous, text: "同文"))
        XCTAssertFalse(older.confirms(previous: previous, text: "同秒"))
    }
}

private extension DollarsHistory {
    func confirms(previous: Self, text: String) -> Bool {
        var notes = DollarsNotes()
        do {
            let id = try notes.stage(text, clearDraft: false) { _ in }
            _ = try notes.prepare(id, history: previous) { _ in }
        } catch {
            XCTFail("准备待发记录失败：\(error)")
            return false
        }
        notes.reconcile(self)
        return notes.outbox.isEmpty
    }
}
