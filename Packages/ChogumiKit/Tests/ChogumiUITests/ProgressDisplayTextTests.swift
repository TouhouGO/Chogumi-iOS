import ChogumiModel
import ChogumiUI
import XCTest

final class ProgressDisplayTextTests: XCTestCase {
    func testCollectionTypeLabelsFollowSubjectTypeVerb() {
        XCTAssertEqual(CollectionType.doing.displayLabel(for: .anime), "在看")
        XCTAssertEqual(CollectionType.doing.displayLabel(for: .book), "在读")
        XCTAssertEqual(CollectionType.doing.displayLabel(for: .music), "在听")
        XCTAssertEqual(CollectionType.doing.displayLabel(for: .game), "在玩")
        XCTAssertEqual(CollectionType.wish.displayLabel(for: .real), "想看")
        XCTAssertEqual(CollectionType.done.displayLabel(for: .book), "读过")
        XCTAssertEqual(CollectionType.onHold.displayLabel(for: .game), "搁置")
        XCTAssertEqual(CollectionType.dropped.displayLabel(for: nil), "抛弃")
    }

    func testEpisodeTypeAndWeekdayLabels() {
        XCTAssertEqual(EpisodeDisplayText.typeLabel(EpisodeType.normal), "本篇")
        XCTAssertEqual(EpisodeDisplayText.typeLabel(EpisodeType.special), "特别篇")
        XCTAssertNil(EpisodeDisplayText.typeLabel(99))
        XCTAssertEqual(EpisodeDisplayText.weekdayLabel(1), "周一")
        XCTAssertEqual(EpisodeDisplayText.weekdayLabel(7), "周日")
        XCTAssertEqual(BookUnit.ep.displayLabel, "话")
        XCTAssertEqual(BookUnit.vol.displayLabel, "卷")
    }
}
