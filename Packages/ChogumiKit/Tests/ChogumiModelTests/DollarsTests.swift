import ChogumiModel
import XCTest

final class DollarsTests: XCTestCase {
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
        XCTAssertNil(room.resolve(100))
        XCTAssertEqual(DollarsHistory.resume(in: room.messages, anchor: a.id, read: b.id), a.id)
        XCTAssertEqual(DollarsHistory.resume(in: room.messages, anchor: "expired", read: a.id), b.id)
        XCTAssertNil(DollarsHistory.resume(in: room.messages, anchor: nil, read: b.id))
        XCTAssertEqual(message("[mask]秘密[/mask]", at: 1).preview, "[剧透内容已隐藏]")
    }

    private func message(_ body: String, at stamp: Int64, mine: Bool = true) -> DollarsMessage {
        DollarsMessage(id: "reused", uid: mine ? 42 : 7, nickname: "昵称", avatar: nil, timestamp: stamp, body: body, mine: mine)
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
}
