import Foundation
import Testing
import LanguageCore
@testable import PackKit

@Suite struct KnownWordsFrequencyTests {
    let plan = LevelPlan(level: .a2, knownRank: 700, coreRank: 1500, knownShare: 0.95)

    @Test func weightBoundaries() {
        // At or below knownRank: fully expected.
        #expect(KnownWords.weight(rank: 1, plan: plan) == 1.0)
        #expect(KnownWords.weight(rank: 700, plan: plan) == 1.0)
        // Between knownRank and coreRank: learning target.
        #expect(KnownWords.weight(rank: 701, plan: plan) == 0.7)
        #expect(KnownWords.weight(rank: 1500, plan: plan) == 0.7)
        // Above coreRank: bonus.
        #expect(KnownWords.weight(rank: 1501, plan: plan) == 0.3)
        #expect(KnownWords.weight(rank: 99999, plan: plan) == 0.3)
        // No rank: bonus.
        #expect(KnownWords.weight(rank: nil, plan: plan) == 0.3)
    }

    @Test func weightedFractionCommonWordsScoreHigher() {
        // Two texts with the same 50% known ratio, but one knows the common words.
        let commonKnown = KnownWords.weightedFraction(
            lemmaCounts: ["it:il:art": 50, "it:rare:n": 50],
            known: ["it:il:art"],
            ranks: ["it:il:art": 10, "it:rare:n": 5000],
            plan: plan)
        let rareKnown = KnownWords.weightedFraction(
            lemmaCounts: ["it:il:art": 50, "it:rare:n": 50],
            known: ["it:rare:n"],
            ranks: ["it:il:art": 10, "it:rare:n": 5000],
            plan: plan)
        #expect(commonKnown > rareKnown)
    }

    @Test func weightedFractionAllKnown() {
        let result = KnownWords.weightedFraction(
            lemmaCounts: ["a": 10, "b": 20],
            known: ["a", "b"],
            ranks: ["a": 1, "b": 5000],
            plan: plan)
        #expect(result == 1.0)
    }

    @Test func weightedFractionNoneKnown() {
        let result = KnownWords.weightedFraction(
            lemmaCounts: ["a": 10, "b": 20],
            known: [],
            ranks: ["a": 1, "b": 5000],
            plan: plan)
        #expect(result == 0.0)
    }

    @Test func weightedFractionEmptyText() {
        let result = KnownWords.weightedFraction(
            lemmaCounts: [:], known: ["a"], ranks: [:], plan: plan)
        #expect(result == 0.0)
    }

    @Test func strengthFractionPartialCredit() {
        // A word at 0.5 strength contributes half its count.
        let result = KnownWords.strengthFraction(
            lemmaCounts: ["a": 50, "b": 50],
            strengths: ["a": 1.0, "b": 0.5])
        #expect(result == 0.75)
    }

    @Test func strengthFractionUnknownLemma() {
        // A lemma with no strength entry counts as 0.
        let result = KnownWords.strengthFraction(
            lemmaCounts: ["a": 100],
            strengths: [:])
        #expect(result == 0.0)
    }

    @Test func strengthFractionAllStrong() {
        let result = KnownWords.strengthFraction(
            lemmaCounts: ["a": 30, "b": 70],
            strengths: ["a": 0.9, "b": 0.8])
        #expect(abs(result - 0.83) < 0.001)
    }
}

@Suite struct LevelPlanTests {
    @Test func allLevelsHavePlans() {
        for level in Level.allCases {
            let plan = LevelPlan.plan(for: level)
            #expect(plan.level == level)
            #expect(plan.knownRank < plan.coreRank)
        }
    }

    @Test func knownRankIncreasesWithLevel() {
        #expect(LevelPlan.plan(for: .a1).knownRank < LevelPlan.plan(for: .a2).knownRank)
        #expect(LevelPlan.plan(for: .a2).knownRank < LevelPlan.plan(for: .b1).knownRank)
        #expect(LevelPlan.plan(for: .b1).knownRank < LevelPlan.plan(for: .b2).knownRank)
    }
}
