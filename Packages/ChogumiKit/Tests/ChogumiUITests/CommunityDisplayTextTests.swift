import ChogumiModel
import ChogumiUI
import XCTest

final class CommunityDisplayTextTests: XCTestCase {
    func testAllCommunityMonoIndexDisplayLabelsAreNonEmpty() {
        for item in RakuenFilter.allCases {
            XCTAssertFalse(CommunityDisplayText.label(for: item).isEmpty)
        }
        for item in GroupTopicScope.allCases {
            XCTAssertFalse(CommunityDisplayText.label(for: item).isEmpty)
        }
        for item in TopicSort.allCases {
            XCTAssertFalse(CommunityDisplayText.label(for: item).isEmpty)
        }
        for item in MonoWorkSort.allCases {
            XCTAssertFalse(CommunityDisplayText.label(for: item).isEmpty)
        }
        for item in IndexCategory.allCases {
            XCTAssertFalse(CommunityDisplayText.label(for: item).isEmpty)
        }
        for item in IndexEntrySort.allCases {
            XCTAssertFalse(CommunityDisplayText.label(for: item).isEmpty)
        }
    }
}
