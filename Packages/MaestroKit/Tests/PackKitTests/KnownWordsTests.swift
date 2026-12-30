import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct KnownWordsTests {
    func known(_ counts: [String: Int], baseline: Set<String> = [], strengths: [String: Double] = [:]) -> Double {
        KnownWords.fraction(lemmaCounts: counts, baseline: baseline, strengths: strengths)
    }

    @Test func aKnownWordCountsInFullAndAWeakerOneInPart() {
        #expect(known(["a": 8, "b": 1, "c": 1], strengths: ["a": 0.5, "b": 0.9]) == 0.9)
        #expect(known(["a": 1, "b": 1], strengths: ["a": 1, "b": 0.25]) == 0.75)
        #expect(known(["a": 1]) == 0)
        #expect(known([:]) == 0)
    }

    @Test func theBaselineCountsInFull() {
        #expect(known(["il": 6, "casa": 4], baseline: ["il"]) == 0.6)
        #expect(known(["il": 1], baseline: ["il"], strengths: ["il": 0.1]) == 1)
    }

    @Test func aGoodFitIsWithinReach() {
        let share = known(["il": 60, "casa": 32, "gatto": 8], baseline: ["il"], strengths: ["casa": 0.8])
        #expect(KnownWords.goodFit.contains(share))
    }

    @Test(arguments: ["it", "de"]) func ranksMatchTheLevelPlans(language: String) throws {
        // Packages/MaestroKit/Tests/PackKitTests/ is four folders below the repository's root.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        for level in Level.allCases {
            let plan = try String(contentsOf: root.appendingPathComponent("content/\(language)/curriculum/\(level.rawValue).md"), encoding: .utf8)
            #expect(plan.contains("knownRank: \(LevelPlan.knownRank(for: level))\n"), "\(language) \(level.rawValue)")
        }
    }
}
