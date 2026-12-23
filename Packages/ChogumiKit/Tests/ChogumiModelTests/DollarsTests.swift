import ChogumiModel
import XCTest

final class DollarsTests: XCTestCase {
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
