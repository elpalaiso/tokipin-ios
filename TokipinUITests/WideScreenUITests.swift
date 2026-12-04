import XCTest

/// UX v0.4 on an iPad simulator, driven through the real UI (no host access): two panes, the editor
/// in the day pane, typing with hardware-keyboard events, rotation while typing, and the sample
/// tour's last question as a bottom panel. Screenshots are attached to the result bundle.
/// Split View and stylus input cannot be driven from XCUITest and are not covered here.
final class WideScreenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        app?.terminate()
    }

    private func launch(_ arguments: [String] = ["-uiTestRangeFixture"]) {
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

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
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private var window: CGRect { app.windows.firstMatch.frame }
    private var today: XCUIElement { onScreen("오늘") }
    private var add: XCUIElement { onScreen("기록 추가") }
    private var field: XCUIElement { app.textFields.firstMatch }

    private func hasFocus(_ element: XCUIElement) -> Bool { (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false }

    func testTwoPanesSideBySideInPortraitAndLandscape() {
        launch()
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        // 오늘 sits in the left (calendar) pane, + in the right (day) pane.
        XCTAssertLessThan(today.frame.midX, window.midX)
        XCTAssertGreaterThan(add.frame.midX, window.midX)
        shot("portrait two panes")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertLessThan(today.frame.midX, window.midX)
        XCTAssertGreaterThan(add.frame.midX, window.midX)
        shot("landscape two panes")
    }

    func testEditorOpensInTheDayPaneAndKeepsTypingThroughRotation() {
        launch()
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // The editor takes the day pane only.
        XCTAssertGreaterThanOrEqual(field.frame.minX, window.midX - 1)
        if !hasFocus(field) { field.tap() }
        // Hardware-keyboard events (digits are the same on every layout); the left arrow moves the caret.
        for key in ["1", "2", "3"] { field.typeKey(key, modifierFlags: []) }
        field.typeKey(XCUIKeyboardKey.leftArrow.rawValue, modifierFlags: [])
        field.typeKey("4", modifierFlags: [])
        XCTAssertEqual(field.value as? String, "1243")
        shot("editor in the day pane")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssertTrue(hasFocus(field), "the field kept focus through rotation")
        field.typeKey("5", modifierFlags: [])
        XCTAssertEqual(field.value as? String, "12453", "text and caret kept through rotation")
        shot("editor after rotation")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        field.typeKey("6", modifierFlags: [])
        XCTAssertEqual(field.value as? String, "124563")
    }

    /// §5: rotating while Hangul is being composed neither drops nor doubles what was typed.
    /// (Whether composition continues is up to the keyboard, so only the letters are checked.)
    func testHangulBeingComposedSurvivesRotation() throws {
        launch()
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !hasFocus(field) { field.tap() }
        // The simulator's hardware layout follows its Korean input source: g k s = 한.
        for key in ["g", "k", "s"] { field.typeKey(key, modifierFlags: []) }
        let typed = field.value as? String ?? ""
        guard typed == "한" else { throw XCTSkip("no Korean hardware layout here (got \(typed))") }
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        let after = field.value as? String ?? ""
        XCTAssertEqual(after.filter { $0 == "한" }.count, 1, "composed text kept once: \(after)")
        shot("hangul after rotation")
    }

    func testSearchTypesWithHardwareKeys() {
        launch()
        let search = onScreen("기록 검색")
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        // Figma 545:5714 (2026-12-03): the tools capsule with 검색 sits in the day pane header.
        XCTAssertGreaterThan(search.frame.midX, window.midX, "search button lives in the day pane tools")
        search.tap()
        let box = app.textFields.firstMatch   // one line since large text stage 2
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        XCTAssertLessThan(box.frame.maxX, window.midX + 1, "the search list takes the calendar pane")
        for key in ["2", "0"] { box.typeKey(key, modifierFlags: []) }
        XCTAssertEqual(box.value as? String, "20")
        shot("search in the calendar pane")
    }

    func testTourLastQuestionIsABottomPanelWithinTheColumn() {
        launch(["-uiTestFreshInstall"])
        sleep(6)
        shot("fresh install")
        let start = app.buttons["trial.start"]
        let next = app.buttons["trial.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 15) || start.waitForExistence(timeout: 1))
        // Leave the guide, then ask to start: the last question.
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["입력 안내 닫기", "탐색 안내 닫기"])).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        let keepExploring = onScreen("계속 둘러보기")
        XCTAssertTrue(keepExploring.waitForExistence(timeout: 5))
        shot("tour leave-guide panel")
        keepExploring.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let confirm = app.buttons["trial.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        sleep(1)
        shot("tour last question")
        XCTAssertLessThanOrEqual(confirm.frame.width, 640)
        XCTAssertGreaterThan(confirm.frame.midY, window.height * 0.6, "the panel sits at the bottom")
        XCTAssertEqual(confirm.frame.midX, window.midX, accuracy: 2, "centred in the column")
    }

    /// v0.4 review: deleting the last record in two panes empties the journal and the window goes
    /// back to one column; the undo notice must still be there and bring the record back.
    func testUndoAfterDeletingTheLastRecordInTwoPanes() {
        launch(["-uiTestOneRecordToday"])
        let more = onScreen("이날 기록 메뉴")
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(more.frame.midX, window.midX, "the day pane's 기록 메뉴")
        more.tap()
        let delete = onScreen("이날 기록 삭제")
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "이날 기록 1개 삭제")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let undo = onScreen("실행 취소")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "the undo notice survived the change to one column")
        shot("undo after the last record")
        undo.tap()
        XCTAssertTrue(onScreen("이날 기록 메뉴").waitForExistence(timeout: 5), "the record is back")
    }

    /// v0.4 review §1: the software keyboard does not change the layout (two panes stay in a
    /// landscape window whose height minus the keyboard is under 480), and the editor's tool bar sits
    /// right above the keyboard. Skipped when the simulator has a hardware keyboard connected.
    func testSoftwareKeyboardKeepsTwoPanesAndTheToolbarAboveIt() throws {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !hasFocus(field) { field.tap() }
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 3) else { throw XCTSkip("hardware keyboard connected: no software keyboard") }
        sleep(1)
        shot("software keyboard, landscape")
        // On an 11-inch or mini iPad in landscape this is under 480: the window minus the keyboard
        // would have been a single column before the fix.
        print("window \(window.size), keyboard \(keyboard.frame.height), left \(window.height - keyboard.frame.height)")
        XCTAssertTrue(today.exists && today.frame.midX < window.midX, "the calendar pane stays")
        XCTAssertGreaterThanOrEqual(field.frame.minX, window.midX - 1, "the editor stays in the day pane")
        let tools = app.descendants(matching: .any)["입력 종류"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 3), "the editor's tool bar")
        XCTAssertLessThanOrEqual(tools.frame.maxY, keyboard.frame.minY + 1, "tool bar above the keyboard")
        XCTAssertGreaterThan(tools.frame.maxY, keyboard.frame.minY - 80, "and right above it, not padded twice")
    }

    /// v0.4 §3 (7efb087): saving in two panes keeps the calendar pane's level (월간 stays 월간).
    func testSavingInTwoPanesKeepsTheCalendarLevel() {
        launch()
        let menu = onScreen(NSPredicate(format: "label BEGINSWITH %@", "탐색 보기"))
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let month = onScreen("월간 달력")
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        month.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "탐색 보기, 월간 달력")).firstMatch.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !hasFocus(field) { field.tap() }
        field.typeKey("7", modifierFlags: [])
        onScreen("기록 저장").tap()
        sleep(1)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "탐색 보기, 월간 달력")).firstMatch.waitForExistence(timeout: 5),
                      "the calendar pane is still the month calendar after saving")
        shot("after saving in two panes")
    }
}
