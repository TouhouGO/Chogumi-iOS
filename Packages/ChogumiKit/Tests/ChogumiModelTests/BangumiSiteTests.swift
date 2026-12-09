import ChogumiModel
import XCTest

final class BangumiSiteTests: XCTestCase {
    func testBusinessDatePinnedToAsiaShanghaiAcrossMidnight() {
        // 2026-11-23T16:30:00Z = UTC 11月23日，但在北京时间已是 2026-11-24 00:30（周二）
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = utcCal.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 16, minute: 30))!
        let millis = Int64(date.timeIntervalSince1970 * 1000)

        let day = BangumiSite.businessDate(atMillis: millis)
        XCTAssertEqual(day.year, 2026)
        XCTAssertEqual(day.month, 11)
        XCTAssertEqual(day.day, 24)
        XCTAssertEqual(day.isoWeekday, 2)
    }

    func testBusinessDateMapsSundayToISO7() {
        // 2026-11-22 是周日：北京时间 12:00 对应 2026-11-22T04:00:00Z
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = utcCal.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 4, minute: 0))!
        let day = BangumiSite.businessDate(atMillis: Int64(date.timeIntervalSince1970 * 1000))
        XCTAssertEqual(day.isoWeekday, 7)
    }

    func testAccountSessionViewerIdAndSignedInAccountIsMe() {
        let incomplete = AccountSession(generation: 1, userId: 42, username: nil, hasToken: true)
        XCTAssertFalse(incomplete.isAuthenticated)
        XCTAssertEqual(incomplete.viewerId, AccountSession.anonymousViewerId)
        XCTAssertEqual(incomplete.sessionState, .unauthenticated)

        let authed = AccountSession(generation: 2, userId: 42, username: "Albert", hasToken: true)
        XCTAssertTrue(authed.isAuthenticated)
        XCTAssertEqual(authed.viewerId, 42)
        if case .authenticated(let account) = authed.sessionState {
            XCTAssertTrue(account.isMe("albert"))
            XCTAssertTrue(account.isMe("ALBERT"))
            XCTAssertTrue(account.isMe("42"))
            XCTAssertFalse(account.isMe("other"))
        } else {
            XCTFail("Expected authenticated state")
        }
    }
}
