import XCTest

/// The sample tour's story step at large text (iPhone): the guide and the week rail leave the day
/// little room, so 오늘 / ✎ step aside and the story the step points at stays readable. Screenshots
/// are attached to the result bundle.
final class TourStoryLargeTextUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
    }

    override func tearDown() { app?.terminate() }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Walks the tour with 다음 until the story step's guide shows.
    private func reachStoryStep(size: String) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTestFreshInstall", "-UIPreferredContentSizeCategoryName", size]
        app.launch()
        let next = app.buttons["trial.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        let guide = app.staticTexts["조각 아래에 그날의 이야기도 쓸 수 있어요."]
        for _ in 0..<20 where !guide.exists {
            if next.exists && next.isHittable { next.tap() }
            sleep(1)
        }
        XCTAssertTrue(guide.waitForExistence(timeout: 5), "story step reached")
        sleep(1)
    }

    private var story: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "이야기, ")).firstMatch
    }

    func testLargeTextStoryStepKeepsTheStoryClear() {
        reachStoryStep(size: "UICTContentSizeCategoryAccessibilityL")
        shot("story step, AX L")
        XCTAssertFalse(app.buttons["이날 기록 편집"].isHittable, "✎ steps aside at large text")
        XCTAssertTrue(story.exists)
        XCTAssertLessThan(story.frame.minY, app.windows.firstMatch.frame.maxY - 60, "the story starts on screen")
    }

    func testDefaultTextStoryStepKeepsTheButtons() {
        reachStoryStep(size: "UICTContentSizeCategoryL")
        shot("story step, default")
        XCTAssertTrue(app.buttons["이날 기록 편집"].waitForExistence(timeout: 3), "✎ stays at the default size")
    }
}
