import ChogumiModel
import ChogumiUI
import XCTest

final class PreferencesAndStatsDisplayTextTests: XCTestCase {
    func testAllEnumDisplayTextsAreNonEmpty() {
        for sort in ProgressSort.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: sort).isEmpty)
        }
        for mode in ThemeMode.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: mode).isEmpty)
        }
        for mode in ExperienceMode.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: mode).isEmpty)
        }
        for quality in CoverQuality.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: quality).isEmpty)
        }
        for size in ReadingTextSize.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: size).isEmpty)
        }
        for data in StatsData.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: data).isEmpty)
        }
        for family in SmileyCatalog.Family.allCases {
            XCTAssertFalse(PreferencesAndStatsDisplayText.label(for: family).isEmpty)
        }
    }
}
