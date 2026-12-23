import XCTest

/// Talk (HANDOFF.md 3.12), with a scripted stand-in for the cloud model.
final class TalkTests: XCTestCase {
    @MainActor
    func testAConversationFromTheTextsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-onboarded", "YES", "-uiTab", "texts", "-uiTalk", "-uiRoute", "page:vita-quotidiana-01"]
        app.launch()
        let row = app.buttons["textPage.talk"]
        XCTAssertTrue(row.waitForExistence(timeout: 30), "The text's page has no Talk")
        row.tap()
        let topic = app.buttons["talk.topic"].firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 10), "There is no topic to pick")
        topic.tap()

        let field = app.descendants(matching: .any)["talk.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "The conversation didn't open")
        field.tap()
        field.typeText("Ieri ho andato al mercato")
        let send = app.buttons["talk.send"], tip = app.staticTexts["talk.tip"]
        send.tap()
        // Typed text hides the iPad's keyboard. The tap can bring it back, which moves Send away from the tap.
        if !tip.waitForExistence(timeout: 5), send.isEnabled { send.tap() }
        XCTAssertTrue(tip.waitForExistence(timeout: 10), "The mistake has no tip")

        app.buttons["talk.finish"].tap()
        XCTAssertTrue(app.staticTexts["talk.end"].waitForExistence(timeout: 5), "The conversation didn't end")
        app.buttons["talk.done"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Done didn't lead back to the text's page")
        XCTAssertEqual(row.value as? String, "Done", "The text isn't marked as talked about")
    }
}
