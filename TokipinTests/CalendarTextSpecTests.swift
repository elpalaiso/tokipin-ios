import SwiftUI
import XCTest
@testable import Tokipin

/// UX v0.9 calendar text groups, against `CalendarText` (the port of
/// ../tokipin/native-spec/v0.10/calendar-text.cjs (unchanged from v0.9)). The file is the one `NativeUXSpecTests` pins.
@MainActor
final class CalendarTextSpecTests: XCTestCase {
    static let groups: Set<String> = ["miniMonthDays", "monthCell", "monthWeekdays", "weekRail", "monthRail"]

    private static var cached: [String: Any]?
    private func spec() throws -> [String: Any] {
        if let cached = Self.cached { return cached }
        let data = try Data(contentsOf: NativeUXSpecTests.specURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        Self.cached = json
        return json
    }

    private func cases(_ group: String) throws -> [(id: String, given: [String: Any], expected: [String: Any])] {
        let tests = try XCTUnwrap(spec()["tests"] as? [[String: Any]])
        let found = tests.filter { $0["group"] as? String == group }.map {
            ($0["id"] as? String ?? "?", $0["given"] as? [String: Any] ?? [:], $0["expected"] as? [String: Any] ?? [:])
        }
        XCTAssertFalse(found.isEmpty, "No cases for \(group)")
        return found
    }

    private func number(_ value: Any?) -> CGFloat { CGFloat((value as? NSNumber)?.doubleValue ?? 0) }
    private func day(_ value: Any?) -> DayKey { DayKey(string: value as? String ?? "")! }

    func testConstantsMatchTheDocument() throws {
        let text = try XCTUnwrap(spec()["calendarText"] as? [String: Any])
        let dots = try XCTUnwrap(text["yearDots"] as? [String: Any])
        XCTAssertEqual(number(dots["recordedDot"]), CalendarText.recordedDot)
        XCTAssertEqual(number(dots["otherDot"]), CalendarText.otherDot)
        XCTAssertEqual(Double(number(dots["otherDotOpacity"])), CalendarText.otherDotOpacity)
        let cell = try XCTUnwrap(text["monthCell"] as? [String: Any])
        XCTAssertEqual(number(cell["sidePadding"]), CalendarText.cellSidePadding)
        XCTAssertEqual(cell["previewSample"] as? String, CalendarText.previewSample)
        let rail = try XCTUnwrap(text["weekRail"] as? [String: Any])
        XCTAssertEqual(rail["counts"] as? [Int], CalendarText.weekRailCounts)
        XCTAssertEqual(number(rail["circleGap"]), CalendarText.weekRailCircleGap)
        XCTAssertEqual(number(rail["circleMin"]), CalendarText.weekRailCircleMin)
        XCTAssertEqual(number(rail["circlePadding"]), CalendarText.weekRailCirclePadding)
        let months = try XCTUnwrap(text["monthRail"] as? [String: Any])
        XCTAssertEqual(number(months["capsuleMinWidth"]), ScreenChrome.monthRailCapsule.width)
        XCTAssertEqual(number(months["capsuleMinHeight"]), ScreenChrome.monthRailCapsule.height)
        XCTAssertEqual(number(months["slotGap"]), CalendarText.monthRailSlotGap)
        XCTAssertEqual(number(months["maxShare"]), CalendarText.monthRailMaxShare)
    }

    func testMiniMonthDaysCases() throws {
        for c in try cases("miniMonthDays") {
            let days = CalendarText.miniMonthDays(cellWidth: number(c.given["cellWidth"]), numberWidth: number(c.given["numberWidth"]))
            XCTAssertEqual(days.rawValue, c.expected["days"] as? String, c.id)
        }
    }

    func testMonthCellCases() throws {
        for c in try cases("monthCell") {
            let cell = CalendarText.monthCell(columnWidth: number(c.given["columnWidth"]), numberWidth: number(c.given["numberWidth"]),
                                              previewWidth: number(c.given["previewWidth"]), itemCount: c.given["itemCount"] as? Int ?? 0,
                                              countWidth: number(c.given["countWidth"]))
            XCTAssertEqual(cell.content.rawValue, c.expected["content"] as? String, c.id)
            XCTAssertEqual(cell.numberScale, number(c.expected["numberScale"]), accuracy: 0.001, c.id)
            if c.expected["countScale"] == nil {
                XCTAssertNil(cell.countScale, c.id)
            } else {
                XCTAssertEqual(cell.countScale ?? -1, number(c.expected["countScale"]), accuracy: 0.001, c.id)
            }
        }
    }

    func testMonthWeekdaysCases() throws {
        for c in try cases("monthWeekdays") {
            let row = CalendarText.monthWeekdays(columnWidth: number(c.given["columnWidth"]), shortWidth: number(c.given["shortWidth"]),
                                                 veryShortWidth: number(c.given["veryShortWidth"]))
            XCTAssertEqual(row.names.rawValue, c.expected["names"] as? String, c.id)
            XCTAssertEqual(row.scale, number(c.expected["scale"]), accuracy: 0.001, c.id)
        }
    }

    func testWeekRailCases() throws {
        for c in try cases("weekRail") {
            let rail = CalendarText.weekRail(railWidth: number(c.given["railWidth"]), numberHeight: number(c.given["numberHeight"]),
                                             weekdayWidth: number(c.given["weekdayWidth"]), selected: day(c.given["selected"]),
                                             weekStart: day(c.given["weekStart"]))
            XCTAssertEqual(rail.visible, c.expected["visible"] as? Int, c.id)
            XCTAssertEqual(rail.circle, number(c.expected["circle"]), c.id)
            XCTAssertEqual(rail.first, day(c.expected["first"]), c.id)
            XCTAssertEqual(rail.last, day(c.expected["last"]), c.id)
            XCTAssertEqual(rail.step, c.expected["step"] as? Int, c.id)
        }
    }

    func testMonthRailCases() throws {
        for c in try cases("monthRail") {
            let rail = CalendarText.monthRail(railWidth: number(c.given["railWidth"]), numberWidth: number(c.given["numberWidth"]),
                                              numberHeight: number(c.given["numberHeight"]))
            let capsule = try XCTUnwrap(c.expected["capsule"] as? [String: Any])
            XCTAssertEqual(rail.capsule.width, number(capsule["width"]), c.id)
            XCTAssertEqual(rail.capsule.height, number(capsule["height"]), c.id)
            XCTAssertEqual(rail.slot, number(c.expected["slot"]), c.id)
        }
    }

    /// The default text size keeps the design: seven days on the rail and day numbers in the year
    /// view at 320 and wider, the month cells' previews, the month rail's 60-wide slots.
    func testDefaultSizeKeepsTheDesign() {
        let size = DynamicTypeSize.large
        for width: CGFloat in [300, 320, 390] {
            let rail = WeekRailMetrics(typeSize: size, paneWidth: width).layout(selected: DayKey(year: 2026, month: 11, day: 25))
            XCTAssertEqual(rail.visible, 7, "week rail at \(width)")
        }
        let number = CalendarText.widestDayNumber(CalendarText.font(MiniMonth.daySize, .bold, size))
        let tile320 = (320 - 32 - 28 - 20) / 3.0
        XCTAssertEqual(CalendarText.miniMonthDays(cellWidth: (tile320 - 12) / 7, numberWidth: number), .numbers)
        let preview = CalendarText.width(CalendarText.previewSample, CalendarText.font(9.5, .regular, size))
        let cell = CalendarText.monthCell(columnWidth: (300 - 32) / 7, numberWidth: CalendarText.widestDayNumber(CalendarText.font(14, .semibold, size)),
                                          previewWidth: preview, itemCount: 2)
        XCTAssertEqual(cell, CalendarText.MonthCell(content: .preview, numberScale: 1, countScale: nil))
        XCTAssertEqual(MonthRailMetrics(typeSize: size, railWidth: 390).slot, 60)
    }

    /// The largest size: the rail shows three days, month numbers stop at their cell, the cells count.
    func testLargestSizeAt320() {
        let size = DynamicTypeSize.accessibility5
        let rail = WeekRailMetrics(typeSize: size, paneWidth: 320).layout(selected: DayKey(year: 2026, month: 11, day: 25))
        XCTAssertEqual(rail.visible, 3)
        XCTAssertEqual(rail.first, DayKey(year: 2026, month: 11, day: 24))
        let preview = CalendarText.width(CalendarText.previewSample, CalendarText.font(9.5, .regular, size))
        let cell = CalendarText.monthCell(columnWidth: (320 - 32) / 7, numberWidth: CalendarText.widestDayNumber(CalendarText.font(14, .semibold, size)),
                                          previewWidth: preview, itemCount: 2)
        XCTAssertEqual(cell.content, CalendarText.CellContent.count)
        XCTAssertLessThan(cell.numberScale, 1)
    }
}
