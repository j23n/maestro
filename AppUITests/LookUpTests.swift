import XCTest

/// The Look up tab (HANDOFF.md 3.3): what needed help is listed, its page explains it with words that open
/// help, and "Got it" takes it off the list.
final class LookUpTests: XCTestCase {
    private let base = ["-uiTesting", "-onboarded", "YES", "-uiTab", "lookUp"]

    @MainActor
    func testGotItTakesAnItemOffTheList() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiSeed"]
        app.launch()
        let items = app.buttons.matching(NSPredicate(format: "label CONTAINS 'needed a hint' OR label CONTAINS 'saw the answer'"))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 30), "Nothing is listed to revisit")
        let before = items.count
        items.firstMatch.tap()

        let gotIt = app.buttons["reference.gotIt"].firstMatch
        XCTAssertTrue(gotIt.waitForExistence(timeout: 10), "The page doesn't show why it's listed")
        gotIt.tap()
        XCTAssertTrue(gotIt.waitForNonExistence(timeout: 10), "\"Got it\" left the panel on the page")

        // On the iPad the list is still beside the page.
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        if back.exists { back.tap() }
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 10), "The list didn't come back")
        XCTAssertEqual(items.count, before - 1, "The item is still listed")
    }

    @MainActor
    func testAWordOfAnExampleOpensHelp() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "grammar:imperfetto"]
        app.launch()
        let word = app.links["pioveva"].firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 30), "The example's words aren't links")
        word.tap()
        XCTAssertTrue(app.scrollViews["help"].waitForExistence(timeout: 10), "Help didn't open")
        app.buttons["closeHelp"].tap()
        XCTAssertTrue(app.scrollViews["help"].waitForNonExistence(timeout: 10), "Help didn't close")
    }

    /// The answer comes first, with its card, then the verb's page.
    @MainActor
    func testSearchAnswersFirst() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiQuery", "andavamo"]
        app.launch()
        let keep = app.buttons["Remember andavamo"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 30), "The form has no Remember button")
        XCTAssertEqual(app.staticTexts["andavamo"].firstMatch.exists, true, "The answer doesn't show what was typed")
        let verb = app.buttons.matching(NSPredicate(format: "label CONTAINS 'the verb and its forms'")).firstMatch
        XCTAssertTrue(verb.exists, "The answer doesn't lead to the verb")
        verb.tap()
        XCTAssertTrue(app.buttons["Play andare"].waitForExistence(timeout: 10), "The verb's page didn't open")
    }

    @MainActor
    func testSearchFindsPhrases() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiQuery", "order"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ordering food or drink'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "Search didn't find the phrases for ordering")
        row.tap()
        XCTAssertTrue(app.staticTexts["Ways to say it"].waitForExistence(timeout: 10), "The phrases didn't open")
    }
}
