import XCTest

/// v0.4 moved keyboard avoidance into PaneContainer (each pane takes the keyboard that overlaps it).
/// On iPhone (one column) the editor's tool bar and the search results must still sit right above
/// the software keyboard and move with it. Needs the simulator's hardware keyboard disconnected
/// (see README); skipped otherwise.
final class PhoneKeyboardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        app = XCUIApplication()
        app.launchArguments = ["-uiTestRangeFixture"]
        app.launch()
    }

    override func tearDown() { app?.terminate() }

    /// The on-screen button with this label. Keyboard-shortcut buttons share names with visible
    /// controls but have no frame (UX v0.4 §6.3), so they are skipped.
    private func onScreen(_ label: String) -> XCUIElement { onScreen(NSPredicate(format: "label == %@", label)) }
    private func onScreen(_ predicate: NSPredicate) -> XCUIElement {
        let query = app.buttons.matching(predicate)
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if let shown = query.allElementsBoundByIndex.first(where: { $0.exists && $0.frame.width > 0 && $0.frame.width.isFinite }) { return shown }
            usleep(200_000)
        } while Date() < deadline
        return query.firstMatch
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private func softwareKeyboard() throws -> XCUIElement {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 3) else { throw XCTSkip("hardware keyboard connected: no software keyboard") }
        return keyboard
    }

    func testEditorToolBarSitsOnTheKeyboardAndMovesWithIt() throws {
        let add = onScreen("기록 추가")
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let keyboard = try softwareKeyboard()
        let tools = app.descendants(matching: .any)["입력 종류"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 3))
        // Sample while the keyboard is still settling: the bar must never be under it.
        for _ in 0..<6 {
            if keyboard.exists { XCTAssertLessThanOrEqual(tools.frame.maxY, keyboard.frame.minY + 1) }
            usleep(80_000)
        }
        sleep(1)
        XCTAssertLessThanOrEqual(tools.frame.maxY, keyboard.frame.minY + 1, "tool bar above the keyboard")
        XCTAssertGreaterThan(tools.frame.maxY, keyboard.frame.minY - 80, "and right above it, not padded twice")
        shot("iPhone editor with the software keyboard")
    }

    func testSearchResultsEndAboveTheKeyboard() throws {
        let search = onScreen("기록 검색")
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        let box = app.textFields.firstMatch   // one line since large text stage 2
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        let keyboard = try softwareKeyboard()
        box.typeText("부엌")
        sleep(1)
        shot("iPhone search with the software keyboard")
        // A SwiftUI list reaches under the keyboard and insets its content, so check the content:
        // scrolled to the end, the last row sits above the keyboard.
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "부엌"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 3))
        for _ in 0..<12 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
        }
        sleep(1)
        // By frame, not isHittable: with the keyboard up the simulator reports rows in plain view
        // as not hittable.
        let screen = app.windows.firstMatch.frame
        let visible = rows.allElementsBoundByIndex.filter { $0.frame.minY >= screen.minY && $0.frame.maxY <= screen.maxY }
        let last = try XCTUnwrap(visible.max { $0.frame.maxY < $1.frame.maxY })
        XCTAssertLessThanOrEqual(last.frame.maxY, keyboard.frame.minY + 1, "the last result clears the keyboard")
        XCTAssertGreaterThan(last.frame.maxY, keyboard.frame.minY - 120, "and ends right above it")
        shot("iPhone search scrolled to the end")
    }
}
