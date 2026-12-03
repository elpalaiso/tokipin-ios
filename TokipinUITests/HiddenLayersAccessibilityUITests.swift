import XCTest

/// The explore screen keeps the year, month, 기록한 날 and day views alive and shows one (two in two
/// panes). VoiceOver must only reach what is shown: a hidden grid's cells are invisible but were in
/// the accessibility tree. A day's cell or card is labelled "<날짜>, 사과, …"; a day view row is
/// just "사과", so each count below is the number of date grids VoiceOver can reach.
final class HiddenLayersAccessibilityUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDown() { app?.terminate() }

    private func launch(_ arguments: [String]) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        let notNow = app.buttons["지금은 안 함"]
        if notNow.waitForExistence(timeout: 3) { notNow.tap() }
        sleep(2)
    }

    /// Today's month cell or 기록한 날 card.
    private var todayEntries: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", 사과, "))
    }

    /// The year view's headers ("2026년, 기록 있음").
    private var yearHeaders: XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "년, 기록"))
    }

    func testOnlyTheShownViewIsInTheAccessibilityTree() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("one column") }
        launch(["-uiTestDayFixture"])
        XCTAssertTrue(app.staticTexts["사과"].waitForExistence(timeout: 10))
        XCTAssertEqual(todayEntries.count, 0, "일간: no hidden month cell or card")
        XCTAssertEqual(yearHeaders.count, 0, "일간: no hidden year view")

        launch(["-uiTestOpenRecords"])
        XCTAssertTrue(todayEntries.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(todayEntries.count, 1, "기록한 날: the card only, not the hidden month cell")
        XCTAssertEqual(yearHeaders.count, 0, "기록한 날: no hidden year view")
        // "바나나" may only be the card's own text (the card reads as one element), not a day row.
        let card = todayEntries.firstMatch.frame
        for text in app.staticTexts.matching(identifier: "바나나").allElementsBoundByIndex {
            XCTAssertTrue(card.contains(text.frame), "기록한 날: no hidden day view rows (\(text.frame))")
        }
    }

    func testTwoPanesExposeTheCalendarLevelAndTheDayOnly() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("two panes") }
        launch(["-uiTestDayFixture"])
        XCTAssertTrue(app.staticTexts["사과"].waitForExistence(timeout: 10), "the day pane")
        // The calendar pane shows one level; the other two stay out of the tree.
        XCTAssertLessThanOrEqual(todayEntries.count, 1, todayEntries.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
        if todayEntries.count == 1 { XCTAssertEqual(yearHeaders.count, 0, "a month or 기록한 날 pane hides the year view") }
    }
}
