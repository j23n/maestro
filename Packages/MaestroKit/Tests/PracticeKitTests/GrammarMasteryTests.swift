import Foundation
import LanguageCore
import Testing
@testable import PracticeKit

@Suite struct GrammarMasteryTests {
    func isMastered(_ outcomes: [Outcome], days: Double = 0, card: Double? = nil) -> Bool {
        GrammarMastery.isMastered(GrammarMastery.mastery(drillOutcomes: outcomes, daysSinceLastDrill: days, cardRetrievability: card))
    }

    @Test func nothingPracticedIsNotMastered() {
        #expect(GrammarMastery.mastery(drillOutcomes: []) == 0)
    }

    @Test func twoDrillsRightMasterATopicAndOneDoesNot() {
        #expect(!isMastered([.firstTry]))
        #expect(isMastered([.firstTry, .firstTry]))
        #expect(!isMastered([.firstTry, .afterHint]))
        #expect(!isMastered([.shown, .shown, .shown]))
    }

    @Test func onlyTheLatestDrillsCount() {
        let missed = Array(repeating: Outcome.shown, count: 10), right = Array(repeating: Outcome.firstTry, count: 10)
        #expect(isMastered(missed + right))
        #expect(!isMastered(right + missed))
    }

    @Test func masteryFades() {
        let right = Array(repeating: Outcome.firstTry, count: 10)
        let fresh = GrammarMastery.mastery(drillOutcomes: right)
        let later = GrammarMastery.mastery(drillOutcomes: right, daysSinceLastDrill: GrammarMastery.decayHalfLifeDays)
        #expect(abs(later - fresh / 2) < 0.001)
        #expect(isMastered(right, days: 60) && !isMastered(right, days: 180))
    }

    @Test func aCardKeptUpWithMastersATopic() {
        #expect(isMastered([], card: 0.9))
        #expect(!isMastered([], card: 0.5))
        #expect(isMastered([.firstTry, .firstTry], days: 365, card: 0.9), "a card fades on its own schedule")
    }
}

@Suite struct GrammarGraphTests {
    let graph = GrammarGraph([
        .init(id: "present", level: .a1),
        .init(id: "perfect", level: .a2, prerequisites: ["present"]),
        .init(id: "imperfect", level: .a2, prerequisites: ["present"]),
        .init(id: "pluperfect", level: .b1, prerequisites: ["perfect", "imperfect"]),
    ])

    func unmet(_ topics: String..., mastered: Set<String> = [], level: Level = .a1) -> Set<String> {
        graph.unmetPrerequisites(of: topics, mastered: mastered, level: level)
    }

    @Test func prerequisitesOfPrerequisitesCount() {
        #expect(unmet("pluperfect") == ["perfect", "imperfect", "present"])
        #expect(unmet("present").isEmpty && unmet("unknown").isEmpty && unmet().isEmpty)
    }

    @Test func masteredTopicsAreMet() {
        #expect(unmet("perfect", mastered: ["present"]).isEmpty)
        #expect(unmet("pluperfect", mastered: ["perfect", "present"]) == ["imperfect"])
        #expect(unmet("pluperfect", mastered: ["perfect", "imperfect"]).isEmpty, "what a known topic builds on is known too")
    }

    @Test func topicsBelowTheLearnersLevelAreMet() {
        #expect(unmet("perfect", level: .a2).isEmpty)
        #expect(unmet("pluperfect", level: .a2) == ["perfect", "imperfect"])
        #expect(unmet("pluperfect", level: .b1).isEmpty)
    }

    @Test func aTextDoesNotWaitForWhatItIntroduces() {
        #expect(unmet("present", "perfect").isEmpty)
    }
}
