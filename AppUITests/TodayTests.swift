import XCTest

/// The app opens on Today (HANDOFF.md 3.10): the next lesson opens its text's page, and what is due can be reviewed.
final class TodayTests: XCTestCase {
    private let base = ["-uiTesting", "-onboarded", "YES"]

    @MainActor
    func testANewLearnerStartsWithALesson() {
        let app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        let lesson = app.buttons["today.lesson"]
        XCTAssertTrue(lesson.waitForExistence(timeout: 30), "Today has no lesson")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["What you read comes back here to review."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["today.remember"].exists, "Remember is listed with nothing due")
        app.swipeDown()
        lesson.tap()
        XCTAssertTrue(app.buttons["textPage.next"].waitForExistence(timeout: 10), "The lesson didn't open its text's page")
    }

    /// Whatever the date, there are other texts to choose from.
    @MainActor
    func testOtherTextsArePutForward() {
        let app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(app.buttons["today.lesson"].waitForExistence(timeout: 30), "Today has no lesson")
        let other = app.buttons.matching(Self.anyText).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5), "Today puts no other texts forward")
        if !other.isHittable { app.swipeUp() }
        other.tap()
        XCTAssertTrue(app.buttons["textPage.next"].waitForExistence(timeout: 10), "The text's page didn't open")
    }

    /// Settings is a button on the iPhone's Today, and in the sidebar or the tab bar on the iPad.
    @MainActor
    func testSettingsOpens() {
        let app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(app.buttons["today.lesson"].waitForExistence(timeout: 30), "Today has no lesson")
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        XCTAssertEqual(app.buttons["today.settings"].exists, !pad)
        if pad {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Settings'")).firstMatch.tap()
        } else {
            app.buttons["today.settings"].tap()
        }
        XCTAssertTrue(app.staticTexts["Texts on this device"].waitForExistence(timeout: 10), "Settings didn't open")
    }

    private static var anyText: NSPredicate { NSPredicate(format: "identifier BEGINSWITH 'cover.'") }

    /// Texts starts at the learner's level, and its menu brings back the rest.
    @MainActor
    func testTextsStartAtTheLearnersLevel() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiTab", "texts"]
        app.launch()
        let level = app.buttons["texts.level"]
        XCTAssertTrue(level.waitForExistence(timeout: 30), "Texts has no level filter")
        XCTAssertTrue(level.label.hasPrefix("Level "), "Texts starts with every level")
        level.tap()
        let all = app.buttons["All levels"]
        XCTAssertTrue(all.waitForExistence(timeout: 5), "The menu didn't open")
        all.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'texts.level' AND label BEGINSWITH 'All levels'")).firstMatch
            .waitForExistence(timeout: 5), "All levels can't be picked")
    }

    @MainActor
    func testTextsAreSearchedAndFiltered() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiTab", "texts"]
        app.launch()
        let news = app.buttons["filter.News"], filter = app.buttons["filter.Not read yet"]
        XCTAssertTrue(news.waitForExistence(timeout: 30), "Texts has no filters")
        // The last one is off the iPhone's edge.
        if UIDevice.current.userInterfaceIdiom == .phone { news.swipeLeft() }
        filter.tap()
        let clear = app.buttons["texts.clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "The filter shows no results")
        XCTAssertTrue(app.buttons.matching(Self.anyText).firstMatch.exists, "A new learner has nothing left to read")
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 5), "The filter can't be taken back")
        let search = app.textFields["texts.search"]
        search.tap()
        search.typeText("zzzz")
        XCTAssertTrue(app.staticTexts["No texts"].waitForExistence(timeout: 5), "Nothing says that no text fits")
    }

    @MainActor
    func testWhatIsDueIsReviewedOneByOne() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiSeed"]
        app.launch()
        let remember = app.buttons["today.remember"]
        XCTAssertTrue(app.buttons["today.lesson"].waitForExistence(timeout: 30), "Today has no lesson")
        // It's under the other texts.
        app.swipeUp()
        XCTAssertTrue(remember.waitForExistence(timeout: 5), "Nothing is due")
        remember.tap()
        let show = app.buttons["review.showAnswer"]
        XCTAssertTrue(show.waitForExistence(timeout: 10), "The review didn't open")
        for _ in 0..<12 {
            guard show.waitForExistence(timeout: 2) else { break }
            show.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Easy'")).firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["review.practice"].waitForExistence(timeout: 5), "What needed help in practice didn't come after the cards")
        app.finishDrills()
        XCTAssertTrue(app.buttons["today.allTexts"].waitForExistence(timeout: 10), "The review didn't lead back to Today")
        XCTAssertTrue(remember.waitForNonExistence(timeout: 5), "Remember is still listed after the review")
    }
}
