import XCTest

/// A cold launch opens 월간 달력 on today's month (UX v0.7 §1), also when the journal reaches back
/// years. 0.2.1 opened at the top of the list instead (the first month of the range): the first
/// scroll was dropped before the list had its size. Uses `-uiTestRangeFixture` (records from
/// 2017.05 on, with folded empty periods). Month titles are found by their spoken label
/// ("2026년 12월"), as VoiceOver reads them.
final class LaunchMonthUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        app = XCUIApplication()
        app.launchArguments = ["-uiTestRangeFixture"]
        app.launch()
    }

    override func tearDown() { app?.terminate() }

    private var now: DateComponents { Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date()) }
    private var thisMonth: String { "\(now.year!)년 \(now.month!)월" }
    private var thisYear: String { "\(now.year!)년" }

    /// The first element with this label that is on screen in the top part of the window (not only
    /// built in the list, nor in a hidden layer moved aside).
    private func nearTop(_ predicate: NSPredicate) -> XCUIElement? {
        let window = app.windows.firstMatch.frame
        return app.descendants(matching: .any).matching(predicate).allElementsBoundByIndex.first { element in
            element.exists && element.isHittable && element.frame.minX >= window.minX && element.frame.maxX <= window.maxX
                && element.frame.minY >= window.minY && element.frame.minY < window.minY + window.height * 0.4
        }
    }

    private func monthTitle(_ label: String) -> NSPredicate { NSPredicate(format: "label == %@", label) }

    private func waitNearTop(_ predicate: NSPredicate, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if nearTop(predicate) != nil { return true }
            usleep(200_000)
        } while Date() < deadline
        return false
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testColdLaunchOpensOnTodaysMonth() {
        XCTAssertTrue(waitNearTop(monthTitle(thisMonth)), "today's month is not at the top after launch")
        // It stays there once the other levels are built (they come in one a frame after the first).
        sleep(1)
        shot("launch")
        XCTAssertNotNil(nearTop(monthTitle(thisMonth)), "today's month moved away after launch")
        XCTAssertNil(nearTop(monthTitle("2017년 5월")), "the list is at its first month")
    }

    func testTodayButtonAndYearStillReveal() {
        XCTAssertTrue(waitNearTop(monthTitle(thisMonth)))
        // Scroll back in time, then 오늘 brings today's month back.
        let list = app.windows.firstMatch
        for _ in 0..<4 { list.swipeDown(velocity: .fast) }
        XCTAssertNil(nearTop(monthTitle(thisMonth)))
        app.buttons["오늘"].firstMatch.tap()
        XCTAssertTrue(waitNearTop(monthTitle(thisMonth), timeout: 5), "오늘 did not bring today's month back")

        // Up to 연간: it opens on this year, not on the first year of the range.
        let back = app.buttons["연간 달력으로"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let yearTitle = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", thisYear, thisYear + ",")
        XCTAssertTrue(waitNearTop(yearTitle, timeout: 5), "연간 did not open on this year")
        shot("year")
    }

    /// From the first month of a long journal, one tap of 오늘 lands on today's month (0.2.1 and
    /// 0.2.2 needed several taps: each went only part of the way).
    func testOneTapOfTodayFromTheFirstMonth() {
        XCTAssertTrue(waitNearTop(monthTitle(thisMonth)))
        let window = app.windows.firstMatch
        var swipes = 0
        while nearTop(monthTitle("2017년 5월")) == nil && swipes < 60 {
            window.swipeDown(velocity: .fast)
            swipes += 1
        }
        XCTAssertNotNil(nearTop(monthTitle("2017년 5월")), "could not scroll back to the first month")
        sleep(1)
        app.buttons["오늘"].firstMatch.tap()
        sleep(2)
        shot("after one tap of 오늘")
        XCTAssertNotNil(nearTop(monthTitle(thisMonth)), "one tap of 오늘 did not reach today's month")
    }
}
