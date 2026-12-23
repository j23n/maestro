import XCTest

/// The reader opens, and so does its tap-for-help: a sheet on the iPhone, a card beside the word on the iPad.
/// Each test fails when the screen doesn't appear in time.
final class ReaderTests: XCTestCase {
    private let reader = ["-uiTesting", "-onboarded", "YES", "-uiTab", "texts", "-uiRoute", "text:racconti-brevi-03"]

    @MainActor
    func testReaderOpens() {
        let app = XCUIApplication()
        app.launchArguments = reader
        app.launch()
        XCTAssertTrue(app.scrollViews["reader"].waitForExistence(timeout: 30), "The reader didn't open")
        XCTAssertTrue(app.buttons["Read aloud"].isHittable, "The reader's toolbar doesn't respond")
    }

    @MainActor
    func testHelpOpens() {
        let app = XCUIApplication()
        app.launchArguments = reader + ["-uiToken", "auto"]
        app.launch()
        XCTAssertTrue(app.scrollViews["help"].waitForExistence(timeout: 30), "Help didn't open")
        app.buttons["closeHelp"].tap()
        XCTAssertTrue(app.scrollViews["help"].waitForNonExistence(timeout: 10), "Help didn't close")
        XCTAssertTrue(app.buttons["Read aloud"].isHittable, "The reader didn't come back after help")
    }

    /// Help's links push onto a stack (the reader's under the card, the sheet's on the iPhone), and
    /// Back returns to the text with help still open.
    @MainActor
    func testHelpLinkComesBackToHelp() throws {
        let app = XCUIApplication()
        app.launchArguments = reader + ["-uiToken", "auto"]
        app.launch()
        XCTAssertTrue(app.scrollViews["help"].waitForExistence(timeout: 30), "Help didn't open")
        let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'In dictionary'")).firstMatch
        // The sample dictionary that make test-app builds may not have the word.
        try XCTSkipUnless(link.waitForExistence(timeout: 5), "The word has no dictionary entry in this content")
        link.tap()
        XCTAssertTrue(app.scrollViews["help"].waitForNonExistence(timeout: 10), "The dictionary entry didn't open")
        // On the iPhone the reader's own bar, behind the sheet, has a Back button too: take the lowest bar's.
        let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.buttons["BackButton"].exists }
        guard let bar = bars.max(by: { $0.frame.minY < $1.frame.minY }) else {
            XCTFail("No Back button after opening the dictionary entry")
            return
        }
        bar.buttons["BackButton"].tap()
        XCTAssertTrue(app.scrollViews["help"].waitForExistence(timeout: 10), "Help didn't come back after Back")
    }

    /// On the iPad, help lies over the text without moving it, and the words around it still open theirs.
    @MainActor
    func testHelpLeavesTheTextInPlace() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The iPhone shows help in a sheet")
        let app = XCUIApplication()
        app.launchArguments = reader
        app.launch()
        let page = app.scrollViews["reader"], help = app.scrollViews["help"]
        let first = page.links["eravamo"].firstMatch, second = page.links["ragazzi"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 30), "The text's words aren't links")
        let word = first.frame, neighbor = second.frame

        first.tap()
        XCTAssertTrue(help.buttons["Play eravamo"].waitForExistence(timeout: 10), "Help didn't open")
        XCTAssertEqual(second.frame.minX, neighbor.minX, accuracy: 1, "Help moved the text sideways")
        XCTAssertEqual(second.frame.minY, neighbor.minY, accuracy: 1, "Help moved the text up or down")
        // A link's frame takes in the line spacing below its letters, about a quarter of its height, where the card may start.
        let letters = CGRect(x: word.minX, y: word.minY, width: word.width, height: word.height * 0.7)
        XCTAssertFalse(help.frame.intersects(letters), "Help at \(help.frame) covers its word at \(word)")
        XCTAssertLessThan(help.frame.minY - word.maxY, 60, "Help isn't beside its word")

        second.tap()
        XCTAssertTrue(help.buttons["Play ragazzi"].waitForExistence(timeout: 10), "Another word didn't open its help")

        page.staticTexts["Il treno per Bologna"].firstMatch.tap()
        XCTAssertTrue(help.waitForNonExistence(timeout: 10), "A tap beside help didn't close it")
    }
}
