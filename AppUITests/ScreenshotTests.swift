import XCTest

/// Opens each main screen and keeps a screenshot of it, so the UI can be checked against the mocks
/// without a device. `make screenshots` runs it on an iPhone and an iPad simulator and exports the
/// screenshots to .build/Screenshots. Each screen is a fresh launch that opens it directly through
/// launch arguments (App/Model/UITesting.swift), so one screen that doesn't render can't hide the rest.
final class ScreenshotTests: XCTestCase {
    /// The screens: a name and the launch arguments that open it.
    private let screens: [(name: String, arguments: [String])] = [
        ("01-onboarding", ["-onboarded", "NO"]),
        ("02-today", ["-uiTab", "today", "-uiSeed"]),
        ("02b-today-new", ["-uiTab", "today"]),
        ("03-texts", ["-uiTab", "texts", "-uiSeed"]),
        ("03b-text-page", ["-uiTab", "texts", "-uiRoute", "page:racconti-brevi-03"]),
        ("04-reader", ["-uiTab", "texts", "-uiRoute", "text:racconti-brevi-03"]),
        ("04b-reader-help", ["-uiTab", "texts", "-uiRoute", "text:racconti-brevi-03", "-uiToken", "auto"]),
        ("05-practise", ["-uiTab", "texts", "-uiRoute", "practice:racconti-brevi-03"]),
        ("05a-talk", ["-uiTab", "texts", "-uiTalk", "-uiRoute", "talk:racconti-brevi-03"]),
        ("05b-listen", ["-uiTab", "texts", "-uiRoute", "listen:racconti-brevi-03"]),
        ("06-look-up", ["-uiTab", "lookUp", "-uiSeed"]),
        ("06b-look-up-new", ["-uiTab", "lookUp"]),
        ("06c-text-references", ["-uiTab", "lookUp", "-uiSeed", "-uiRoute", "references:racconti-brevi-03"]),
        ("07-look-up-answer", ["-uiTab", "lookUp", "-uiQuery", "andavamo"]),
        ("07b-look-up-english", ["-uiTab", "lookUp", "-uiQuery", "order"]),
        ("08-entry", ["-uiTab", "lookUp", "-uiRoute", "entry:it:andare:v"]),
        ("09-verb-table", ["-uiTab", "lookUp", "-uiRoute", "verb:it:andare:v"]),
        ("10-grammar-topic", ["-uiTab", "lookUp", "-uiSeed", "-uiRoute", "grammar:imperfetto"]),
        ("11-grammar-index", ["-uiTab", "lookUp", "-uiSeed", "-uiRoute", "grammarIndex"]),
        ("12-phrases", ["-uiTab", "lookUp", "-uiSeed", "-uiRoute", "phrase:order"]),
        ("13-phrase-index", ["-uiTab", "lookUp", "-uiRoute", "phraseIndex"]),
        ("14-remember", ["-uiTab", "remember", "-uiSeed"]),
        ("14b-cards", ["-uiTab", "remember", "-uiSeed", "-uiRoute", "cards:word"]),
        ("15-review", ["-uiTab", "remember", "-uiSeed", "-uiReview"]),
        ("16-review-practice", ["-uiTab", "remember", "-uiSeedPractice", "-uiReview"]),
        ("17-settings", ["-uiTab", "today", "-uiRoute", "settings"]),
    ]

    @MainActor
    func testScreens() {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        for screen in screens {
            // -uiTesting: an empty in-memory learner store. Onboarding is done unless the screen says.
            let onboarded = screen.arguments.contains("-onboarded") ? [] : ["-onboarded", "YES"]
            app.launchArguments = ["-uiTesting"] + onboarded + screen.arguments
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 10)
            sleep(3)
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "\(pad ? "iPad" : "iPhone")-\(screen.name)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }
}
