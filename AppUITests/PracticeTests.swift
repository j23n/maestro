import XCTest

/// A text's page (HANDOFF.md 3.11) leads through the text and every part of Practise (3.9), and says what's
/// done.
final class PracticeTests: XCTestCase {
    private let base = ["-uiTesting", "-onboarded", "YES", "-uiTab", "texts"]

    @MainActor
    func testAPageLeadsThroughTheTextAndPractise() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "page:vita-quotidiana-01"]
        app.launch()
        let next = app.buttons["textPage.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 30), "The text's page didn't open")
        XCTAssertEqual(next.label, "Start reading")
        next.tap()

        // The end of the text leads to Practise, which starts with the questions.
        let reader = app.scrollViews["reader"]
        XCTAssertTrue(reader.waitForExistence(timeout: 10), "The reader didn't open")
        let practise = app.buttons["reader.practice"]
        for _ in 0..<10 where !practise.isHittable { reader.swipeUp() }
        XCTAssertTrue(practise.isHittable, "The text has no way on to Practise")
        practise.tap()
        XCTAssertTrue(app.buttons["question.choice.0"].waitForExistence(timeout: 10), "Practise doesn't start with the questions")

        // Closed after the questions, Practise goes on from there.
        answerQuestions(app)
        XCTAssertTrue(app.buttons["practice.start"].waitForExistence(timeout: 5), "No part came after the questions")
        app.buttons["practice.close"].tap()
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 10), "The text's page didn't come back")
        XCTAssertTrue(next.label.hasPrefix("Practise the"), "The page doesn't offer the next part: \(next.label)")
        XCTAssertEqual(app.buttons["textPage.read"].value as? String, "Done", "The text isn't marked read")
        next.tap()

        // Every part, its answers revealed; the last one skipped.
        let summary = app.staticTexts["practice.summary"]
        let start = app.buttons["practice.start"]
        let reveal = app.buttons["practice.showAnswer"]
        let goOn = app.buttons["practice.continue"]
        var parts = 0, drills = 0
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Practise didn't go on where it was closed")
        for _ in 0..<60 where !summary.exists {
            if start.exists && start.isHittable {
                start.tap()
                parts += 1
            } else if goOn.exists && goOn.isHittable {
                goOn.tap()
                drills += 1
            } else if reveal.exists && reveal.isHittable {
                reveal.tap()
                XCTAssertTrue(goOn.waitForExistence(timeout: 5), "Drill \(drills + 1) didn't finish")
            } else {
                _ = summary.waitForExistence(timeout: 2)
            }
        }
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "Practise didn't end")
        XCTAssertGreaterThanOrEqual(parts, 2, "The text has at least two parts of drills")
        XCTAssertGreaterThanOrEqual(drills, 3, "The text has at least three drills")

        let keep = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remember '")).firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "There is nothing to keep")
        keep.tap()
        let added = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Added to Remember'")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 5), "Keeping an item didn't work")

        app.buttons["practice.done"].tap()
        XCTAssertTrue(next.waitForExistence(timeout: 10), "Done didn't lead back to the text's page")
        XCTAssertEqual(next.label, "Practise again")
    }

    @MainActor
    func testEveryPartCanBeSkipped() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "practice:vita-quotidiana-01"]
        app.launch()
        let skip = app.buttons["practice.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 30), "Practise didn't open")
        for _ in 0..<5 where skip.exists { skip.tap() }
        XCTAssertTrue(app.staticTexts["practice.summary"].waitForExistence(timeout: 5), "Skipping every part didn't end Practise")
    }

    @MainActor
    func testListenHidesTheTextUntilAsked() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "listen:vita-quotidiana-01"]
        app.launch()
        let show = app.buttons["listen.showSentence"]
        XCTAssertTrue(show.waitForExistence(timeout: 30), "The player didn't open")
        let sentence = app.staticTexts["listen.sentence"]
        XCTAssertFalse(sentence.exists, "The sentence shows before the learner asks for it")
        show.tap()
        XCTAssertTrue(sentence.waitForExistence(timeout: 5), "The sentence didn't show")
    }

    /// Picks choices until each question is right.
    @MainActor
    private func answerQuestions(_ app: XCUIApplication) {
        let goOn = app.buttons["question.continue"]
        for _ in 0..<12 where app.buttons["question.choice.0"].waitForExistence(timeout: 2) {
            for n in 0..<4 where !goOn.exists {
                let choice = app.buttons["question.choice.\(n)"]
                if choice.exists && choice.isEnabled { choice.tap() }
                _ = goOn.waitForExistence(timeout: 1)
            }
            XCTAssertTrue(goOn.exists, "No choice was right")
            goOn.tap()
        }
    }
}
