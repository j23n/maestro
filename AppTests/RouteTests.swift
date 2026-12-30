import Testing
@testable import Maestro

/// The navigation stack of each tab, kept across the app being quit in the background (RootView).
@Suite struct RouteTests {
    @Test func pathsSurviveBeingCoded() throws {
        let paths: [AppTab: [Route]] = [
            .today: [.page("inverno-01"), .text("inverno-01"), .listen("inverno-01"), .practice("inverno-01")],
            .texts: [.collection("cronache", allLevels: true), .cards(.verbForm), .feature("f1"), .entry("e1")],
            .remember: [.verb(lemmaID: "it:andare:v", formTag: "cond.pass.1p"), .grammar("future-in-the-past")],
            .lookUp: [.verbIndex, .grammarIndex, .phraseIndex, .phrase("p1"), .references("inverno-01"), .settings, .whatsNew],
        ]
        let data = try JSONEncoder().encode(paths)
        #expect(try JSONDecoder().decode([AppTab: [Route]].self, from: data) == paths)
    }
}
