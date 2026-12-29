import Foundation
import Testing
import PackKit
@testable import PracticeKit

@Suite struct GrammarMasteryTests {
    @Test func noSignalsNoMastery() {
        let m = GrammarMastery.mastery(
            drillOutcomes: [], cardRetrievability: nil,
            daysSinceLastPractice: nil, introduced: false)
        #expect(m == 0)
    }

    @Test func introducedAloneIsLowMastery() {
        let m = GrammarMastery.mastery(
            drillOutcomes: [], cardRetrievability: nil,
            daysSinceLastPractice: nil, introduced: true)
        #expect(m == 0.2)
        #expect(!GrammarMastery.isMastered(m))
    }

    @Test func allFirstTryDrillsMastery() {
        let outcomes = Array(repeating: DrillOutcome.firstTry, count: 10)
        let m = GrammarMastery.mastery(
            drillOutcomes: outcomes, cardRetrievability: nil,
            daysSinceLastPractice: nil, introduced: true)
        #expect(m >= 0.5)
    }

    @Test func allShownDrillsLowMastery() {
        let outcomes = Array(repeating: DrillOutcome.shown, count: 10)
        let m = GrammarMastery.mastery(
            drillOutcomes: outcomes, cardRetrievability: nil,
            daysSinceLastPractice: nil, introduced: true)
        #expect(m <= 0.2)
    }

    @Test func cardRetrievabilityContributes() {
        let m = GrammarMastery.mastery(
            drillOutcomes: [], cardRetrievability: 0.9,
            daysSinceLastPractice: nil, introduced: false)
        #expect(abs(m - 0.36) < 0.001)  // 0.9 * 0.4
    }

    @Test func masteryDecaysOverTime() {
        let outcomes = Array(repeating: DrillOutcome.firstTry, count: 10)
        let fresh = GrammarMastery.mastery(
            drillOutcomes: outcomes, cardRetrievability: nil,
            daysSinceLastPractice: 0, introduced: true)
        let stale = GrammarMastery.mastery(
            drillOutcomes: outcomes, cardRetrievability: nil,
            daysSinceLastPractice: GrammarMastery.decayHalfLifeDays, introduced: true)
        #expect(fresh > stale)
        #expect(abs(stale - fresh * 0.5) < 0.001)
    }

    @Test func masteryClampedToZeroOne() {
        let outcomes = Array(repeating: DrillOutcome.firstTry, count: 20)
        let m = GrammarMastery.mastery(
            drillOutcomes: outcomes, cardRetrievability: 1.0,
            daysSinceLastPractice: nil, introduced: true)
        #expect(m <= 1.0)
        #expect(m >= 0.0)
    }

    @Test func masteredThreshold() {
        #expect(GrammarMastery.isMastered(0.7))
        #expect(GrammarMastery.isMastered(0.9))
        #expect(!GrammarMastery.isMastered(0.69))
        #expect(!GrammarMastery.isMastered(0.0))
    }
}

@Suite struct GrammarGraphTests {
    let graph = GrammarGraph.italian

    @Test func directPrerequisites() {
        #expect(graph.prerequisites(of: "passato-prossimo") == ["presente-indicativo"])
        #expect(graph.prerequisites(of: "presente-indicativo").isEmpty)
        #expect(graph.prerequisites(of: "unknown-topic").isEmpty)
    }

    @Test func transitivePrerequisites() {
        let all = graph.allPrerequisites(of: "congiuntivo-imperfetto")
        #expect(all.contains("congiuntivo-presente"))
        #expect(all.contains("imperfetto"))
        #expect(all.contains("presente-indicativo"))  // transitive through both
    }

    @Test func unmetPrerequisites() {
        // Nothing mastered: all prerequisites are unmet.
        let unmet = graph.unmetPrerequisites(of: "passato-prossimo", mastered: [])
        #expect(unmet == ["presente-indicativo"])

        // Prerequisite mastered: nothing unmet.
        let met = graph.unmetPrerequisites(of: "passato-prossimo", mastered: ["presente-indicativo"])
        #expect(met.isEmpty)
    }

    @Test func unmetTransitivePrerequisites() {
        // congiuntivo-imperfetto needs congiuntivo-presente and imperfetto,
        // which both need presente-indicativo.
        let unmet = graph.unmetPrerequisites(of: "congiuntivo-imperfetto", mastered: ["presente-indicativo"])
        #expect(unmet.contains("congiuntivo-presente"))
        #expect(unmet.contains("imperfetto"))
        #expect(!unmet.contains("presente-indicativo"))
    }

    @Test func noCycles() {
        // Every topic's transitive prerequisites must not include itself.
        for id in graph.nodes.keys {
            #expect(!graph.allPrerequisites(of: id).contains(id), "cycle at \(id)")
        }
    }
}
