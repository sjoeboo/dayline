import XCTest

/// Prompt 11 acceptance, kept as a regression test: with an overdue task, launching shows the rollover sheet.
final class RolloverUITests: XCTestCase {
    @MainActor
    func testOverdueTaskShowsTheRolloverSheetAtLaunch() {
        let app = XCUIApplication()
        // Override any check day left in this simulator's preferences by earlier runs.
        app.launchArguments = ["-DaylineInMemory", "-DaylineSeedSampleData", "-lastRolloverCheckDay", ""]
        app.launch()
        let shown = app.buttons["Reschedule"].waitForExistence(timeout: 30)
        if !shown { print("TREE-START\n\(app.debugDescription)\nTREE-END") }
        XCTAssertTrue(shown, "rollover sheet")
        let notNow = app.buttons["Not Now"]
        notNow.tap()
        // The sheet's own button, not "Reschedule": Today's Overdue header has a Reschedule menu too.
        let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: notNow)
        wait(for: [dismissed], timeout: 5)
    }
}
