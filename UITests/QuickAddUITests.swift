import XCTest

/// Prompt 08 acceptance: typing a quick add creates the right task.
final class QuickAddUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTypingAQuickAddCreatesTheTask() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-DaylineInMemory"]
        app.launch()

        let field = app.textViews["quickAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the inline quick-add row")
        field.tap()
        field.typeText("make coffee 6am tomorrow\n")

        // The receipt is built from the stored task's due day and time.
        let receipt = app.staticTexts["quickAddReceipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertEqual(plain(receipt.label), "Added “make coffee”, Tomorrow, 6:00 AM")

        // Adding from Today doesn't keep a "tomorrow" task there; it's in Upcoming.
        XCTAssertFalse(app.staticTexts["make coffee"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["Upcoming"].firstMatch.tap()
        // Time formatting uses a narrow no-break space before AM/PM, hence the regex.
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label MATCHES %@", "make coffee, Tomorrow, 6:00\\sAM.*")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    /// Replaces the narrow no-break space system time formats use with a plain space.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
