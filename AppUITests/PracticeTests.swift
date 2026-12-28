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

        // The text can be read again before answering.
        app.buttons["question.text"].tap()
        let done = app.buttons["textSheet.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "The text didn't open over the question")
        XCTAssertTrue(app.scrollViews["reader"].waitForExistence(timeout: 5), "The sheet doesn't show the text")
        XCTAssertFalse(app.buttons["reader.practice"].exists, "The sheet leads to another Practise")
        keepScreenshot("The text over a question")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "The text didn't close")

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

    /// The rule comes before its drills, and opens again over a drill, which stays as it was.
    @MainActor
    func testTheGrammarRuleIsAStepAndCanBeLookedUp() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "practice:vita-quotidiana-01"]
        app.launch()
        let skip = app.buttons["practice.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 30), "Practise didn't open")
        for _ in 0..<3 where skip.label != "Skip Grammar" { skip.tap() }
        XCTAssertEqual(skip.label, "Skip Grammar", "The text has no Grammar part")
        let formed = app.staticTexts["How it's formed"].firstMatch
        XCTAssertTrue(formed.waitForExistence(timeout: 5), "The part doesn't explain its rule")
        keepScreenshot("The rule")

        app.buttons["practice.start"].tap()
        let drill = app.scrollViews["practice.drill"]
        XCTAssertTrue(drill.waitForExistence(timeout: 5), "No drill came after the rule")
        XCTAssertFalse(formed.exists, "The rule is still there")
        keepScreenshot("A drill")
        app.buttons["practice.grammar"].tap()
        XCTAssertTrue(formed.waitForExistence(timeout: 5), "The drill's rule didn't open")
        keepScreenshot("The rule over the drill")

        let back = app.buttons["grammarSheet.back"]
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "The list of rules isn't behind the rule")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Articles'")).firstMatch
            .waitForExistence(timeout: 5), "The list doesn't show the other rules")
        app.buttons["grammarSheet.done"].tap()
        XCTAssertTrue(formed.waitForNonExistence(timeout: 5), "The sheet didn't close")
        XCTAssertTrue(app.buttons["practice.showAnswer"].waitForExistence(timeout: 5), "The drill isn't as it was")
    }

    /// With the keyboard open, a typed drill still shows its answer field and the accent keys below it.
    @MainActor
    func testTheKeyboardLeavesTheAccentKeysInView() {
        let app = XCUIApplication()
        // A text whose Grammar part has a typed drill with the sample dictionary too, which CI builds with.
        app.launchArguments = base + ["-uiRoute", "practice:pasqua-04"]
        app.launch()
        let skip = app.buttons["practice.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 30), "Practise didn't open")
        skip.tap()

        let answer = app.textFields["practice.answer"]
        let start = app.buttons["practice.start"], reveal = app.buttons["practice.showAnswer"], goOn = app.buttons["practice.continue"]
        for _ in 0..<40 where !answer.exists {
            if start.exists { start.tap() } else if goOn.exists { goOn.tap() } else if reveal.exists { reveal.tap() }
            _ = answer.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(answer.exists, "The text has no typed drill")

        answer.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        let key = app.buttons["Type à"]
        XCTAssertTrue(key.isHittable, "The accent keys are out of view")
        XCTAssertLessThanOrEqual(answer.frame.maxY, key.frame.minY, "The accent keys cover the answer")
        XCTAssertLessThanOrEqual(key.frame.maxY, app.buttons["practice.check"].frame.minY, "Check covers the accent keys")
        keepScreenshot("A typed drill")
        key.tap()
        XCTAssertEqual(answer.value as? String, "à", "The key didn't type its letter")
    }

    /// VoiceOver reads a sentence's label, which says where a word is missing until the drill is done.
    @MainActor
    func testVoiceOverSaysWhereAWordIsMissing() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "practice:vita-quotidiana-01"]
        app.launch()
        let skip = app.buttons["practice.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 30), "Practise didn't open")
        skip.tap()

        let gapped = app.staticTexts.matching(NSPredicate(format: "identifier == 'practice.sentence' AND label CONTAINS 'blank'")).firstMatch
        let start = app.buttons["practice.start"], reveal = app.buttons["practice.showAnswer"], goOn = app.buttons["practice.continue"]
        for _ in 0..<20 where !gapped.exists {
            if start.exists { start.tap() } else if goOn.exists { goOn.tap() } else if reveal.exists { reveal.tap() }
            _ = gapped.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(gapped.exists, "No sentence says where its word is missing")

        reveal.tap()
        XCTAssertTrue(goOn.waitForExistence(timeout: 5), "The drill didn't finish")
        XCTAssertFalse(app.staticTexts["practice.sentence"].label.contains("blank"), "The sentence isn't read with its answer")
    }

    /// With the largest text, the reply to a mistake used to stay below the screen, so Check seemed to do nothing.
    @MainActor
    func testTheReplyToAMistakeComesIntoView() {
        let app = XCUIApplication()
        app.launchArguments = base + ["-uiRoute", "practice:vita-quotidiana-01", "-textScale", "<real>1.5</real>"]
        app.launch()
        let skip = app.buttons["practice.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 30), "Practise didn't open")
        for _ in 0..<3 where skip.label != "Skip Grammar" { skip.tap() }
        app.buttons["practice.start"].tap()

        // The first drill asks for the words of a tense, and this isn't one.
        let word = app.buttons["Sabato"].firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5), "The part doesn't start with the words of its tense")
        word.tap()
        let check = app.buttons["practice.check"]
        check.tap()
        let reply = app.descendants(matching: .any)["practice.feedback"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5), "A mistake gets no reply")
        // The page takes a moment to scroll.
        let inView = NSPredicate { _, _ in reply.frame.maxY <= check.frame.minY }
        let scrolled = XCTNSPredicateExpectation(predicate: inView, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [scrolled], timeout: 5), .completed, "The reply is below the buttons")
    }

    @MainActor
    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
