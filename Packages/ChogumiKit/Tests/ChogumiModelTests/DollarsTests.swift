import ChogumiModel
import XCTest

final class DollarsTests: XCTestCase {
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
