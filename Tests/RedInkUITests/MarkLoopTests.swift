import XCTest

/// The loop a student actually runs: open a past paper, answer a part, be marked.
/// Driven by synthesized touches so it exercises the same surfaces a finger does.
final class MarkLoopTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // The canvas takes finger input (synthesized touches are fingers, not a
        // Pencil) and debug mode lets ink count as an answer on text parts, so a
        // stroke alone can reach the marker.
        app.launchArguments += ["-redink.pencilOnly", "NO", "-redink.debug", "YES"]
        app.launch()
    }

    private func openFirstPart() {
        let paperRow = app.staticTexts["May/June 2024"]
        XCTAssertTrue(paperRow.waitForExistence(timeout: 15), "the shelf should list the bundled papers")
        paperRow.tap()

        let partRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '(a)'")).firstMatch
        XCTAssertTrue(partRow.waitForExistence(timeout: 10), "the paper index should list its parts")
        partRow.tap()

        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 10),
                      "the part page should show the graded answer box")
    }

    // The tab bar has a "Marked" tab, so a prefix match would switch tabs instead
    // of marking — match the mark button by its real labels only.
    private var markButton: XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "label IN {'Mark this answer', 'Mark my drawing', 'Mark it again', 'Mark', 'Again'}"
        )).firstMatch
    }

    /// In debug mode marking opens the debug surface (a full-screen cover titled
    /// "Debug · …") rather than the plain mark sheet.
    private func markSheetAppears(_ message: String) {
        let debugTitle = app.navigationBars.matching(
            NSPredicate(format: "identifier BEGINSWITH 'Debug · '")).firstMatch
        let plainSheet = app.buttons["Back to the page"]
        // Marking with ink on the page reads it first (handwriting recognition),
        // which can take a while on a cold simulator.
        let appeared = debugTitle.waitForExistence(timeout: 45) || plainSheet.waitForExistence(timeout: 5)
        XCTAssertTrue(appeared, message)
        (app.buttons["Close"].exists ? app.buttons["Close"] : plainSheet).tap()
    }

    func testReadMyWritingTurnsInkIntoText() throws {
        openFirstPart()

        let read = app.buttons["Read my writing"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))

        let fullPage = app.buttons["Write on a full page"]
        XCTAssertTrue(fullPage.waitForExistence(timeout: 5))
        fullPage.tap()

        // A tall stroke and a base, roughly a "7" — enough for the recogniser to
        // chew on without promising it a word.
        let window = app.windows.firstMatch
        let top = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45))
        let bottom = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.72))
        top.press(forDuration: 0.05, thenDragTo: bottom)
        let base = window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.72))
        bottom.press(forDuration: 0.05, thenDragTo: base)

        app.buttons["Leave full page"].tap()
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        XCTAssertTrue(read.isEnabled, "ink should arm the read action")

        let field = app.textViews.firstMatch
        let before = (field.value as? String) ?? ""
        read.tap()

        // The read either lands words in the box or explains what went wrong; both
        // prove the recogniser ran. No note and no new text means it never did.
        let note = app.staticTexts.matching(NSPredicate(
            format: "label IN {'Nothing could be made into words. Write a little larger and try again.', 'That page has no strokes left on it.'}"
        )).firstMatch
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(block: { _, _ in
            if note.exists { return true }
            let now = (self.app.textViews.firstMatch.value as? String) ?? ""
            return now != before
        }), object: nil)
        let result = XCTWaiter().wait(for: [expectation], timeout: 30)
        XCTAssertEqual(result, .completed, "the read should transcribe or explain itself")
    }

    func testTypedAnswerIsMarkedAgainstTheScheme() throws {
        openFirstPart()

        let field = app.textViews.firstMatch
        field.tap()
        field.typeText("Glucose is phosphorylated by ATP and split into triose phosphate.")

        XCTAssertTrue(markButton.waitForExistence(timeout: 5))
        markButton.tap()

        markSheetAppears("marking should present the mark sheet")

        // The part remembers what was earned.
        let again = app.buttons.matching(NSPredicate(format: "label == 'Mark it again'")).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "a marked part offers to be marked again")
    }

    func testUnmarkedFilterHidesMarkedPart() throws {
        openFirstPart()
        app.buttons["Write the answer on a full page"].tap()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("ATP")
        app.buttons["Leave full page"].tap()
        markButton.tap()
        markSheetAppears("marking should finish before filtering")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let filter = app.segmentedControls["partFilter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        let allCount = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '(a),'")).count
        filter.buttons["Unmarked"].tap()
        let unmarkedCount = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '(a),'")).count
        XCTAssertLessThan(unmarkedCount, allCount)
        filter.buttons["All parts"].tap()
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '(a),'")).count, allCount)
    }

    func testInkOnTheCanvasReachesTheMarker() throws {
        openFirstPart()

        // The full page of ink: the canvas is the whole screen, so synthesized
        // strokes cannot miss it (on the part page the question card sits where a
        // blind drag would land).
        let fullPage = app.buttons["Write on a full page"]
        XCTAssertTrue(fullPage.waitForExistence(timeout: 5), "the working surface offers a full page")
        fullPage.tap()

        let window = app.windows.firstMatch
        for (x0, x1, y) in [(0.25, 0.75, 0.5), (0.3, 0.7, 0.6), (0.2, 0.6, 0.7)] {
            let from = window.coordinate(withNormalizedOffset: CGVector(dx: x0, dy: y))
            let to = window.coordinate(withNormalizedOffset: CGVector(dx: x1, dy: y))
            from.press(forDuration: 0.05, thenDragTo: to)
        }

        XCTAssertTrue(markButton.waitForExistence(timeout: 5), "the full page keeps the mark action")
        XCTAssertTrue(markButton.isEnabled, "the canvas ink should make the part markable")
        markButton.tap()

        markSheetAppears("ink should carry through to the mark sheet")
    }
}
