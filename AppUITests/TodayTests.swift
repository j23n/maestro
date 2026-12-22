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
        XCTAssertFalse(app.buttons["today.vocabulary"].exists, "Vocabulary is listed with nothing due")
        XCTAssertTrue(app.staticTexts["What you read comes back here to review."].exists)
        lesson.tap()
        XCTAssertTrue(app.buttons["textPage.next"].waitForExistence(timeout: 10), "The lesson didn't open its text's page")
    }

    /// Whatever the date, there are texts a new learner hasn't opened.
    @MainActor
    func testNewTextsArePutForward() {
        let app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        let card = app.buttons["today.newTexts"]
        XCTAssertTrue(card.waitForExistence(timeout: 30), "Today puts no texts forward")
        if !card.isHittable { app.swipeUp() }
        card.tap()
        let cover = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cover.'")).firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 10) || app.buttons["textPage.next"].exists, "The card opened no texts")
    }

    @MainActor
    func testVocabularyIsReviewedCardByCard() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiSeed"]
        app.launch()
        let vocabulary = app.buttons["today.vocabulary"]
        XCTAssertTrue(vocabulary.waitForExistence(timeout: 30), "No cards are due")
        vocabulary.tap()
        let show = app.buttons["review.showAnswer"]
        XCTAssertTrue(show.waitForExistence(timeout: 10), "The review didn't open")
        for _ in 0..<12 where show.waitForExistence(timeout: 2) {
            show.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Easy'")).firstMatch.tap()
        }
        XCTAssertTrue(app.buttons["today.lesson"].waitForExistence(timeout: 10), "The review didn't lead back to Today")
        XCTAssertTrue(vocabulary.waitForNonExistence(timeout: 5), "Vocabulary is still listed after the review")
    }

    @MainActor
    func testQuestionsComeBack() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiSeed"]
        app.launch()
        let comprehension = app.buttons["today.comprehension"]
        XCTAssertTrue(comprehension.waitForExistence(timeout: 30), "No questions are due on a text read a week ago")
        comprehension.tap()
        XCTAssertTrue(app.buttons["question.choice.0"].waitForExistence(timeout: 10), "The questions didn't open")
        app.buttons["review.close"].tap()
        XCTAssertTrue(comprehension.waitForExistence(timeout: 10), "Closing the questions didn't lead back to Today")
    }
}
