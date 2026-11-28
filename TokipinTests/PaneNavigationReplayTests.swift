import XCTest
@testable import Tokipin

/// The 20 shared paneNavigation cases replayed on the app's real AppModel in two panes (not on the
/// Adaptive port): the start state is set, the same call the screen makes runs, and level, calendar
/// level, selected date, committed 기록한 날 month and the tick count are compared with the JSON.
@MainActor
final class PaneNavigationReplayTests: XCTestCase {
    private func level(_ name: Any?) -> ExploreLevel {
        switch name as? String { case "year": .year; case "month": .month; case "recordedDays": .records; default: .day }
    }
    private func name(_ level: ExploreLevel) -> String {
        switch level { case .year: "year"; case .month: "month"; case .records: "recordedDays"; case .day: "day" }
    }
    private func day(_ v: Any?) -> DayKey? { (v as? String).flatMap(DayKey.init(string:)) }
    private func month(_ v: Any?) -> MonthKey? {
        guard let p = (v as? String)?.split(separator: "-").compactMap({ Int($0) }), p.count == 2 else { return nil }
        return MonthKey(year: p[0], month: p[1])
    }

    func testEveryNavigationCaseMatchesOnTheRealAppModel() throws {
        let data = try Data(contentsOf: NativeUXSpecTests.specURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let cases = (json["tests"] as? [[String: Any]] ?? []).filter { $0["group"] as? String == "paneNavigation" }
        XCTAssertEqual(cases.count, 20)
        // Months with records, as the shared cases assume for 기록한 날.
        let listed = [MonthKey(year: 2026, month: 9), MonthKey(year: 2026, month: 11)]
        for test in cases {
            let id = test["id"] as? String ?? "?"
            let g = test["given"] as? [String: Any] ?? [:]
            let e = test["expected"] as? [String: Any] ?? [:]
            let st = g["state"] as? [String: Any] ?? [:]
            let a = g["action"] as? [String: Any] ?? [:]
            let app = AppModel()
            app.twoPane = true
            var ticks = 0
            app.hapticSink = { ticks += 1 }
            let haptics = (g["hapticsEnabled"] as? Bool) ?? true
            app.hapticsEnabled = { haptics }
            app.setNavigationStateForTests(level: level(st["level"]), dayReturnLevel: level(st["dayReturnLevel"]),
                                           selectedDay: day(st["selectedDay"])!, recordsMonth: month(st["recordedMonth"]))
            switch a["type"] as? String {
            case "tapDate": app.openDay(day(a["date"])!)
            case "weekRailTap": app.selectInDay(day(a["date"])!, listedMonths: listed)
            case "daySwipe": app.selectInDay(app.selectedDay.adding(days: (a["days"] as? NSNumber)?.intValue ?? 0), listedMonths: listed)
            case "viewMenu": app.setLevel(level(a["level"]))
            case "tapMonth": app.navigate(to: day(a["selectedDayAfter"])!, level: .month)
            case "recordedMonthCommit": app.commitRecordsMonth(month(a["month"])!)
            case "today": app.goToday(day(a["today"])!)
            case "pinch":
                // ExploreView.finishPinch in the calendar pane: from the level the pane shows.
                guard a["pane"] as? String == "calendar" else { break }
                let from = app.calendarLevel
                let to = InteractionRules.pinchLevel(from: from, scale: CGFloat((a["scaleAtRelease"] as? NSNumber)?.doubleValue ?? 1))
                if to != from { app.navigate(to: day(a["anchorDay"]) ?? app.selectedDay, level: to) }
            default: XCTFail("\(id): unknown action")
            }
            XCTAssertEqual(name(app.level), e["level"] as? String, id)
            XCTAssertEqual(name(app.calendarLevel), e["calendarLevel"] as? String, id)
            XCTAssertEqual(app.selectedDay.string, e["selectedDay"] as? String, id)
            if app.level == .day { XCTAssertEqual(name(app.dayReturnLevel), e["dayReturnLevel"] as? String, id) }
            if let m = e["recordedMonth"] as? String { XCTAssertEqual(app.recordsMonth.id, m, id) }
            XCTAssertEqual(ticks, (e["appTicks"] as? NSNumber)?.intValue, id)
        }
    }
}

/// v0.4 §4: a pinch takes only touches inside the pane that hosts it.
final class PinchAreaTests: XCTestCase {
    func testOnlyTouchesInsideTheCalendarPaneCount() {
        let pane = CGRect(x: 0, y: 0, width: 640, height: 1000)
        XCTAssertTrue(PinchCatcher.accepts(CGPoint(x: 600, y: 500), in: pane))
        // A finger just across the split, in the day pane, is not part of the calendar's pinch.
        XCTAssertFalse(PinchCatcher.accepts(CGPoint(x: 660, y: 500), in: pane))
    }
}

/// v0.4 §4: while a finger moves the calendar pane, following the day pane is dropped.
@MainActor
final class FollowWhileScrollingTests: XCTestCase {
    func testNoFollowWhileTheCalendarIsScrolled() {
        let app = AppModel()
        app.twoPane = true
        app.setNavigationStateForTests(level: .day, dayReturnLevel: .month, selectedDay: DayKey(year: 2026, month: 3, day: 1), recordsMonth: nil)
        app.calendarScrolling = true
        app.followInCalendar(listedMonths: [])
        XCTAssertNil(app.reveal, "no request while the calendar is being scrolled")
        app.calendarScrolling = false
        app.followInCalendar(listedMonths: [])
        XCTAssertEqual(app.reveal?.day, DayKey(year: 2026, month: 3, day: 1), "followed once the calendar is still")
    }
}
