import XCTest

/// The Look up tab (HANDOFF.md 3.3): it opens on what the learner's texts use, answers a search, and its pages'
/// words open help.
final class LookUpTests: XCTestCase {
    private let base = ["-uiTesting", "-onboarded", "YES", "-uiTab", "lookUp"]

    /// Beside the column on the iPad, and behind "All from this text" on the iPhone.
    @MainActor
    func testATextShowsWhatItUses() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiSeed"]
        app.launch()
        let page = app.scrollViews["textReferences"]
        if UIDevice.current.userInterfaceIdiom == .phone {
            let all = app.buttons["lookUp.allFromText"]
            XCTAssertTrue(app.staticTexts["From your texts"].waitForExistence(timeout: 30), "No text is offered")
            for _ in 0..<3 where !(all.exists && all.isHittable) { app.swipeUp() }
            all.tap()
        }
        XCTAssertTrue(page.waitForExistence(timeout: 30), "What the text uses isn't shown")
        let row = page.buttons.element(boundBy: 1)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The text uses nothing")
        row.tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 10), "A row didn't open its page")
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "The page took the place of the text's, with no way back")
        if UIDevice.current.userInterfaceIdiom == .pad {
            // The tabs can cover most of the button and still leave it hittable. It would lie behind this one.
            let tab = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Texts'")).firstMatch
            XCTAssertTrue(tab.exists, "The Texts tab isn't there to compare with")
            XCTAssertFalse(tab.frame.intersects(back.frame), "The tabs lie over the Back button")
        }
        XCTAssertTrue(back.isHittable, "Something lies over the Back button")
        back.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Back didn't lead to the text again")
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

    @MainActor
    func testAnExampleInATableHasItsEnglish() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "grammar:future-in-the-past"]
        app.launch()
        XCTAssertTrue(app.links["capito"].firstMatch.waitForExistence(timeout: 30), "The table's words aren't links")
        XCTAssertTrue(app.staticTexts["that they would understand."].exists, "The table's example has no English")
    }

    /// Its text wraps on an iPhone, so that no column starts off screen.
    @MainActor
    func testATableOfThreeColumnsFitsItsPage() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-activeLanguage", "de", "-uiRoute", "grammar:de:wechselpraepositionen"]
        app.launch()
        let column = app.staticTexts["Wohin? (Akkusativ)"]
        XCTAssertTrue(column.waitForExistence(timeout: 30), "The table isn't there")
        XCTAssertLessThanOrEqual(column.frame.maxX, app.windows.firstMatch.frame.maxX, "The last column is off screen")
        let english = app.staticTexts["I'm hanging the picture on the wall."]
        XCTAssertTrue(english.exists, "The last column has no example")
        XCTAssertLessThanOrEqual(english.frame.maxX, app.windows.firstMatch.frame.maxX, "The example is cut off")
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
