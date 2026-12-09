import ChogumiModel
import XCTest

final class PagedCursorTests: XCTestCase {
    func testNormalSpanAdvancement() {
        XCTAssertEqual(
            PagedCursor.nextOffset(offset: 0, requestedLimit: 50, total: 120, isEmpty: false),
            50
        )
        XCTAssertEqual(
            PagedCursor.nextOffset(offset: 50, requestedLimit: 50, total: 120, isEmpty: false),
            100
        )
        XCTAssertNil(
            PagedCursor.nextOffset(offset: 100, requestedLimit: 50, total: 120, isEmpty: false)
        )
    }

    func testResponseLimitOverridesRequestedLimit() {
        // 请求 limit=50 但服务端实际按 limit=10 返回时，游标按 10 推进，不漏中间 40 条。
        XCTAssertEqual(
            PagedCursor.nextOffset(
                offset: 0,
                requestedLimit: 50,
                total: 35,
                isEmpty: false,
                responseLimit: 10
            ),
            10
        )
        XCTAssertEqual(
            PagedCursor.nextOffset(
                offset: 0,
                requestedLimit: 50,
                total: 35,
                isEmpty: false,
                responseLimit: 0
            ),
            nil
        )
    }

    func testEmptyFilteredMiddlePageStillAdvancesWhenWithinTotal() {
        // 整页被 NSFW 或注销条目过滤为空时，只要 offset + span < total，必须继续往后翻页。
        XCTAssertEqual(
            PagedCursor.nextOffset(offset: 50, requestedLimit: 50, total: 150, isEmpty: true),
            100
        )
    }

    func testUnknownTotalStopsOnEmptyPage() {
        XCTAssertEqual(
            PagedCursor.nextOffset(offset: 0, requestedLimit: 20, total: 0, isEmpty: false),
            20
        )
        XCTAssertNil(
            PagedCursor.nextOffset(offset: 20, requestedLimit: 20, total: 0, isEmpty: true)
        )
    }

    func testPagedListConfirmedEmptyRules() {
        let stillLoading = PagedList<Int>(items: [], total: 0, nextOffset: nil, isLoading: true)
        XCTAssertFalse(stillLoading.isConfirmedEmpty)

        let errored = PagedList<Int>(items: [], total: 0, nextOffset: nil, isLoading: false, error: .offline)
        XCTAssertFalse(errored.isConfirmedEmpty)

        // 本页被服务端过滤为空，但还有后续游标，不算 confirmedEmpty。
        let filteredWithMore = PagedList<Int>(items: [], total: 100, nextOffset: 50, isLoading: false)
        XCTAssertFalse(filteredWithMore.isConfirmedEmpty)

        let reallyEmpty = PagedList<Int>(items: [], total: 0, nextOffset: nil, isLoading: false)
        XCTAssertTrue(reallyEmpty.isConfirmedEmpty)
    }
}
