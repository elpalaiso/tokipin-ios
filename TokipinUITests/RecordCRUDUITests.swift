import XCTest

/// Record create / delete / undo through the real UI on iPhone. Starts on today's 일간 with
/// 사과 · 연남동 · 바나나 (and one record yesterday), from `-uiTestDayFixture`.
/// Each test checks what is on screen right after the action and again after a relaunch, so a
/// deletion that only changed the screen (or only the file) fails.
final class RecordCRUDUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        launch(["-uiTestDayFixture"])
    }

    override func tearDown() { app?.terminate() }

    private func launch(_ arguments: [String]) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

    /// Relaunch without the fixture: what was saved on disk is what shows.
    private func relaunch() {
        launch(["-uiTestOpenToday"])
        // The one-time usage question may come up on a simulator that never answered it.
        let notNow = app.buttons["지금은 안 함"]
        if notNow.waitForExistence(timeout: 3) { notNow.tap() }
    }

    private func onScreen(_ label: String) -> XCUIElement { onScreen(NSPredicate(format: "label == %@", label)) }
    private func onScreen(_ predicate: NSPredicate, timeout: TimeInterval = 10) -> XCUIElement {
        let query = app.buttons.matching(predicate)
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let shown = query.allElementsBoundByIndex.first(where: { $0.exists && $0.frame.width > 0 && $0.frame.width.isFinite && $0.isHittable }) { return shown }
            usleep(200_000)
        } while Date() < deadline
        return query.firstMatch
    }

    /// A piece on screen: a static text in the day view, or an editor row, whose label is
    /// "<종류> <값>" (e.g. "단어 사과").
    private func text(_ value: String) -> XCUIElement {
        let labels = [value] + ["단어", "이모지", "장소", "시간"].map { "\($0) \(value)" }
        return app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    /// Lets insert/close animations finish before frames are compared.
    private func settle() { usleep(1_200_000) }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways; add(a)
    }

    /// Whether a piece with this value is on screen (not only in a hidden layer or an off-screen
    /// page), waiting up to `timeout`.
    private func shown(_ value: String, timeout: TimeInterval = 5) -> Bool {
        let labels = [value] + ["단어", "이모지", "장소", "시간"].map { "\($0) \(value)" }
        let query = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels))
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            // Within the window too: the neighbouring day pages are laid out just off screen.
            let window = app.windows.firstMatch.frame
            if query.allElementsBoundByIndex.contains(where: { $0.exists && $0.isHittable && window.contains($0.frame) }) { return true }
            usleep(200_000)
        } while Date() < deadline
        return false
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }

    /// After `relaunch()` the app opens on today's 일간 (`-uiTestOpenToday`).
    private func openTodayDay() {
        XCTAssertTrue(onScreen("오늘").waitForExistence(timeout: 10))
    }

    private func openEditor() {
        let pencil = onScreen("이날 기록 편집")
        XCTAssertTrue(pencil.waitForExistence(timeout: 10))
        pencil.tap()
        XCTAssertTrue(onScreen("기록 저장").waitForExistence(timeout: 5))
    }

    private func save() {
        onScreen("기록 저장").tap()
        XCTAssertTrue(waitGone(app.buttons["기록 저장"]), "the editor closes after ✓")
    }

    // MARK: Whole day

    func testDeleteWholeDayFromDayMenuEmptiesTheDayAndStaysDeletedAfterRelaunch() {
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 10))
        onScreen("이날 기록 메뉴").tap()
        onScreen("이날 기록 삭제").tap()
        let confirm = onScreen(NSPredicate(format: "label CONTAINS %@", "3개 삭제"))
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "the confirmation names the 3 items")
        confirm.tap()
        XCTAssertTrue(waitGone(text("바나나")))
        XCTAssertFalse(text("사과").exists)
        XCTAssertTrue(onScreen("실행 취소").waitForExistence(timeout: 3))
        XCTAssertTrue(onScreen("기록 추가").waitForExistence(timeout: 3), "an empty day offers +, not the pencil")
        shot("day deleted")

        relaunch()
        openTodayDay()
        XCTAssertTrue(onScreen("기록 추가").waitForExistence(timeout: 5))
        XCTAssertFalse(text("바나나").exists, "the deleted day stays deleted")
        // The editor of the deleted day starts empty: nothing comes back from a draft.
        onScreen("기록 추가").tap()
        XCTAssertTrue(onScreen("기록 저장").waitForExistence(timeout: 5))
        XCTAssertFalse(text("사과").exists)
    }

    func testUndoWholeDayDeleteBringsItemsBackInOrderAndKeepsThem() {
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 10))
        onScreen("이날 기록 메뉴").tap()
        onScreen("이날 기록 삭제").tap()
        onScreen(NSPredicate(format: "label CONTAINS %@", "3개 삭제")).tap()
        XCTAssertTrue(waitGone(text("바나나")))
        onScreen("실행 취소").tap()
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 3))
        settle()
        XCTAssertLessThan(text("사과").frame.minY, text("연남동").frame.minY)
        XCTAssertLessThan(text("연남동").frame.minY, text("바나나").frame.minY)
        XCTAssertTrue(onScreen("이날 기록 편집").waitForExistence(timeout: 3))

        relaunch()
        openTodayDay()
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 5))
        XCTAssertTrue(text("사과").exists)
    }

    func testCancelWholeDayDeleteKeepsEverything() {
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 10))
        onScreen("이날 기록 메뉴").tap()
        onScreen("이날 기록 삭제").tap()
        let cancel = onScreen("취소")
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()
        XCTAssertTrue(text("바나나").exists)
        XCTAssertFalse(onScreen(NSPredicate(format: "label == %@", "실행 취소"), timeout: 1).exists)
    }

    // MARK: Pieces in the editor

    func testSwipeDeleteOnePieceThenSaveRemovesOnlyThatPiece() {
        openEditor()
        let row = text("연남동")
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.swipeLeft()
        let delete = onScreen("삭제")
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        XCTAssertTrue(waitGone(text("연남동")))
        save()
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 5))
        XCTAssertTrue(text("사과").exists)
        XCTAssertFalse(text("연남동").exists, "the day shows the saved deletion")

        relaunch()
        openTodayDay()
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 5))
        XCTAssertFalse(text("연남동").exists, "and so does the file")
    }

    func testUndoInTheEditorPutsThePieceBackBeforeSaving() {
        openEditor()
        text("사과").swipeLeft()
        onScreen("삭제").tap()
        XCTAssertTrue(waitGone(text("사과")))
        onScreen("실행 취소").tap()
        XCTAssertTrue(text("사과").waitForExistence(timeout: 3))
        save()
        XCTAssertTrue(text("사과").waitForExistence(timeout: 5))
        XCTAssertLessThan(text("사과").frame.minY, text("연남동").frame.minY, "back in its first place")
    }

    func testSelectingEveryPieceAndSavingDeletesTheDay() {
        openEditor()
        onScreen("조각 선택").tap()
        for value in ["사과", "연남동", "바나나"] {
            onScreen(NSPredicate(format: "label CONTAINS %@", value)).tap()
        }
        XCTAssertTrue(text("3개 선택").waitForExistence(timeout: 3))
        onScreen("선택한 조각 삭제").tap()
        XCTAssertTrue(waitGone(text("바나나")))
        save()
        XCTAssertTrue(onScreen("기록 추가").waitForExistence(timeout: 5), "the last piece gone: an empty day")
        XCTAssertFalse(text("사과").exists)

        relaunch()
        openTodayDay()
        XCTAssertTrue(onScreen("기록 추가").waitForExistence(timeout: 5))
        XCTAssertFalse(text("사과").exists)
    }

    func testBackAfterDeletingKeepsTheSavedDayUntilSave() {
        openEditor()
        text("바나나").swipeLeft()
        onScreen("삭제").tap()
        XCTAssertTrue(waitGone(text("바나나")))
        onScreen("홈으로, 초안 보관").tap()
        // Back keeps a draft; the saved day is unchanged until ✓.
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 5))
        // Reopening continues the draft without 바나나, and ✓ saves it.
        openEditor()
        XCTAssertFalse(text("바나나").exists)
        save()
        XCTAssertTrue(text("사과").waitForExistence(timeout: 5))
        XCTAssertFalse(text("바나나").exists)
    }

    /// QA bug (2026-12-03): a draft kept with ‹ holds the day's saved items, so after deleting the
    /// whole day, reopening the editor brought them back and ✓ saved them again. Figma 04 "삭제 범위":
    /// the saved items are deleted; the draft's new pieces stay.
    func testDeletedItemsDoNotComeBackFromAKeptDraft() {
        openEditor()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("draftpiece\n")
        XCTAssertTrue(text("draftpiece").waitForExistence(timeout: 3))
        onScreen("홈으로, 초안 보관").tap()
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 5))
        onScreen("이날 기록 메뉴").tap()
        onScreen("이날 기록 삭제").tap()
        onScreen(NSPredicate(format: "label CONTAINS %@", "3개 삭제")).tap()
        XCTAssertTrue(waitGone(text("바나나")))
        onScreen("기록 추가").tap()
        XCTAssertTrue(onScreen("기록 저장").waitForExistence(timeout: 5))
        XCTAssertTrue(text("draftpiece").waitForExistence(timeout: 3), "the new piece of the draft stays")
        XCTAssertFalse(text("사과").exists, "deleted items do not come back")
        XCTAssertFalse(text("바나나").exists)
        save()
        XCTAssertTrue(text("draftpiece").waitForExistence(timeout: 5))
        XCTAssertFalse(text("사과").exists, "✓ does not save the deleted items again")

        relaunch()
        openTodayDay()
        XCTAssertTrue(text("draftpiece").waitForExistence(timeout: 5))
        XCTAssertFalse(text("사과").exists)
    }

    func testUndoAfterDeletingADayWithADraftRestoresBoth() {
        openEditor()
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("draftpiece\n")
        onScreen("홈으로, 초안 보관").tap()
        onScreen("이날 기록 메뉴").tap()
        onScreen("이날 기록 삭제").tap()
        onScreen(NSPredicate(format: "label CONTAINS %@", "3개 삭제")).tap()
        XCTAssertTrue(waitGone(text("바나나")))
        onScreen("실행 취소").tap()
        XCTAssertTrue(text("바나나").waitForExistence(timeout: 3))
        openEditor()
        XCTAssertTrue(text("draftpiece").waitForExistence(timeout: 3), "the draft is back as it was")
        XCTAssertTrue(text("사과").exists)
    }

    // MARK: Create

    func testAddPieceToAnotherDayAndDeleteItFromTheRecordedDays() {
        // Yesterday through the week rail, then + adds a first piece. Wait for today to be on
        // screen first: a swipe during launch is lost. ("어제" alone proves nothing: the other
        // layers and the neighbouring pages keep their texts, so the editor's rows are checked.)
        XCTAssertTrue(shown("사과"))
        app.swipeRight()
        settle()
        openEditor()
        // The editor holds yesterday's piece, not today's (editor rows are labelled "<종류> <값>").
        XCTAssertTrue(app.descendants(matching: .any)["단어 어제"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["단어 사과"].exists, "the editor opened on yesterday")
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("second\n")
        save()
        XCTAssertTrue(text("second").waitForExistence(timeout: 5))
        settle()
        XCTAssertLessThan(text("어제").frame.minY, text("second").frame.minY, "added at the end")

        // 기록한 날: long-pressing a card asks to delete that whole day.
        launch(["-uiTestOpenRecords"])
        let notNow = app.buttons["지금은 안 함"]
        if notNow.waitForExistence(timeout: 3) { notNow.tap() }
        // Only yesterday's card: "2026년 12월 2일 수요일, 어제, second".
        let card = onScreen(NSPredicate(format: "label CONTAINS %@", "어제, second"))
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.press(forDuration: 0.8)
        let confirm = onScreen(NSPredicate(format: "label CONTAINS %@", "2개 삭제"))
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        settle() // a tap while the sheet is still rising is dropped
        confirm.tap()
        XCTAssertTrue(waitGone(confirm), "the sheet closes")
        XCTAssertTrue(waitGone(card))
        XCTAssertTrue(onScreen(NSPredicate(format: "label CONTAINS %@", "바나나")).exists, "today is untouched")
        XCTAssertTrue(onScreen("실행 취소").waitForExistence(timeout: 3))
    }

    /// A sideways swipe that starts on the full-width '이날의 이야기 쓰기' row moves to the other
    /// day; it must not open the story of the day being left (found in the end-of-round run).
    func testSwipeStartingOnTheStoryRowOnlyChangesTheDay() {
        XCTAssertTrue(shown("바나나"))
        let story = app.descendants(matching: .any)["day.story"]
        let row = app.descendants(matching: .any).matching(identifier: "day.story").allElementsBoundByIndex
            .first { $0.isHittable && app.windows.firstMatch.frame.contains($0.frame) } ?? story
        XCTAssertTrue(row.exists)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 240, dy: 0)))
        settle()
        XCTAssertFalse(app.buttons["이야기 저장"].exists, "the story editor stays closed")
        XCTAssertTrue(shown("어제"), "the pager moved to yesterday")
    }
}
