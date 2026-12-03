import XCTest
@testable import Tokipin

/// iOS 27.1 reports a half-open iPhone Duo's hinge as an active division reserved region. These are
/// the frames the iPhone Duo simulator (iOS 27.2) reported to the app window, margins included, and
/// the layouts UX v0.4 §1 asks for with them.
final class DivisionRegionTests: XCTestCase {
    /// Inner screen held upright, half open: a vertical hinge 40 pt wide in the middle of 951×669.
    func testUprightHingeSplitsLeftAndRight() {
        let fold = Adaptive.Fold(divisionFrame: CGRect(x: 455.5, y: 0, width: 40, height: 669))
        XCTAssertEqual(fold, Adaptive.Fold(orientation: .vertical, start: 455.5, end: 495.5, separating: true))
        XCTAssertEqual(Adaptive.layout(width: 951, height: 669, fold: fold),
                       .sideBySide(calendar: CGRect(x: 0, y: 0, width: 455.5, height: 669),
                                   day: CGRect(x: 495.5, y: 0, width: 455.5, height: 669)))
    }

    /// Turned a quarter, half open (tabletop): day above the hinge, calendar below.
    func testTabletopHingeStacksDayAboveCalendar() {
        let fold = Adaptive.Fold(divisionFrame: CGRect(x: 0, y: 455.5, width: 669, height: 40))
        XCTAssertEqual(fold, Adaptive.Fold(orientation: .horizontal, start: 455.5, end: 495.5, separating: true))
        XCTAssertEqual(Adaptive.layout(width: 669, height: 951, fold: fold),
                       .stacked(day: CGRect(x: 14.5, y: 0, width: 640, height: 455.5),
                                calendar: CGRect(x: 14.5, y: 495.5, width: 640, height: 455.5)))
    }

    /// An empty journal stays one column on the larger side even across an active hinge.
    func testEmptyJournalTakesOneSide() {
        let fold = Adaptive.Fold(divisionFrame: CGRect(x: 455.5, y: 0, width: 40, height: 669))
        XCTAssertEqual(Adaptive.layout(width: 951, height: 669, fold: fold, journalEmpty: true),
                       .single(content: CGRect(x: 0, y: 0, width: 455.5, height: 669)))
    }
}
