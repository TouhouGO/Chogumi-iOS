import ChogumiModel
import ChogumiUI
import XCTest

final class SubjectDetailDisplayTextTests: XCTestCase {
    func testAllSubjectDetailAndHomeEnumsHaveNonEmptyChineseLabels() {
        for weight in SubjectRelationWeight.allCases {
            XCTAssertFalse(weight.displayLabel.isEmpty)
        }
        for kind in SubjectRelationKind.allCases {
            XCTAssertFalse(kind.displayLabel.isEmpty)
        }
        for role in CastRole.allCases {
            XCTAssertFalse(role.displayLabel.isEmpty)
        }
        for tier in ControversyTier.allCases {
            XCTAssertFalse(tier.displayLabel.isEmpty)
        }
        for phase in AirPhase.allCases {
            XCTAssertFalse(phase.displayLabel.isEmpty)
        }
        for unit in PaceUnit.allCases {
            XCTAssertFalse(unit.displayLabel.isEmpty)
        }
        let sections: [HomeSection] = [.toWatch, .scheduleOnly, .continue, .inProgress]
        for section in sections {
            XCTAssertFalse(section.displayLabel.isEmpty)
        }
    }
}
