import XCTest

/// The Remember tab (HANDOFF.md 3.4): what needed help in practice is listed with the learner's cards, its page
/// explains it, and the review asks for it again.
final class RememberTests: XCTestCase {
    private let base = ["-uiTesting", "-onboarded", "YES", "-uiTab", "remember", "-uiSeedPractice"]

    @MainActor
    func testGotItTakesAnItemOffTheList() {
        let app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        let items = app.buttons.matching(identifier: "remember.practice")
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 30), "Nothing is listed from practice")
        let before = items.count
        items.firstMatch.tap()

        let gotIt = app.buttons["reference.gotIt"].firstMatch
        XCTAssertTrue(gotIt.waitForExistence(timeout: 10), "The page doesn't show why it's listed")
        gotIt.tap()
        XCTAssertTrue(gotIt.waitForNonExistence(timeout: 10), "\"Got it\" left the panel on the page")

        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 10), "The list didn't come back")
        XCTAssertEqual(items.count, before - 1, "The item is still listed")
    }

    @MainActor
    func testTheReviewAsksForWhatNeededHelp() {
        let app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        let review = app.buttons["remember.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 30), "Nothing is due")
        review.tap()
        XCTAssertTrue(app.staticTexts["review.practice"].waitForExistence(timeout: 10), "The review doesn't say where the drill is from")
        XCTAssertTrue(app.buttons["practice.grammar"].exists, "The rules can't be looked up")
        app.finishDrills()
        XCTAssertTrue(app.staticTexts["Done for today"].waitForExistence(timeout: 10), "The review didn't end")
        XCTAssertTrue(app.staticTexts["Reviewed today"].exists, "What was reviewed isn't listed")
        XCTAssertFalse(review.exists, "The review is still offered")
    }
}

extension XCUIApplication {
    /// Shows the answer of every drill left in a review.
    @MainActor
    func finishDrills() {
        let reveal = buttons["practice.showAnswer"], goOn = buttons["practice.continue"]
        for _ in 0..<12 {
            guard reveal.waitForExistence(timeout: 3) else { return }
            reveal.tap()
            guard goOn.waitForExistence(timeout: 5) else { return }
            goOn.tap()
        }
    }
}
