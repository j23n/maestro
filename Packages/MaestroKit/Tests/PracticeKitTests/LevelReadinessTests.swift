import Foundation
import Testing
import LanguageCore
@testable import PracticeKit

@Suite struct LevelReadinessTests {
    @Test func fullyReady() {
        let r = LevelReadinessModel.readiness(
            level: .a2, totalTextsAtLevel: 10, strongComprehensionTexts: 10,
            coreVocabTotal: 100, coreVocabKnown: 100,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 5)
        #expect(r.overall == 1.0)
        #expect(r.isReady)
        #expect(r.nextLevel == .b1)
        #expect(r.blockers.isEmpty)
    }

    @Test func notReady() {
        let r = LevelReadinessModel.readiness(
            level: .a2, totalTextsAtLevel: 10, strongComprehensionTexts: 2,
            coreVocabTotal: 100, coreVocabKnown: 30,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 1)
        #expect(!r.isReady)
        #expect(r.blockers.count == 3)
    }

    @Test func weightedOverall() {
        let r = LevelReadinessModel.readiness(
            level: .a2, totalTextsAtLevel: 10, strongComprehensionTexts: 5,
            coreVocabTotal: 100, coreVocabKnown: 50,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 5)
        // 0.5 * 0.3 + 0.5 * 0.4 + 1.0 * 0.3 = 0.15 + 0.20 + 0.30 = 0.65
        #expect(abs(r.overall - 0.65) < 0.001)
        #expect(!r.isReady)
    }

    @Test func readyThreshold() {
        let justReady = LevelReadinessModel.readiness(
            level: .a2, totalTextsAtLevel: 10, strongComprehensionTexts: 8,
            coreVocabTotal: 100, coreVocabKnown: 80,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 4)
        // 0.8 * 0.3 + 0.8 * 0.4 + 0.8 * 0.3 = 0.8
        #expect(justReady.isReady)

        let justNot = LevelReadinessModel.readiness(
            level: .a2, totalTextsAtLevel: 10, strongComprehensionTexts: 7,
            coreVocabTotal: 100, coreVocabKnown: 70,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 3)
        // 0.7 * 0.3 + 0.7 * 0.4 + 0.6 * 0.3 = 0.21 + 0.28 + 0.18 = 0.67
        #expect(!justNot.isReady)
    }

    @Test func b2HasNoNextLevel() {
        let r = LevelReadinessModel.readiness(
            level: .b2, totalTextsAtLevel: 10, strongComprehensionTexts: 10,
            coreVocabTotal: 100, coreVocabKnown: 100,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 5)
        #expect(r.nextLevel == nil)
        #expect(!r.isReady, "B2 is the highest level; there's nowhere to advance to")
    }

    @Test func emptyLevelNotReady() {
        let r = LevelReadinessModel.readiness(
            level: .a1, totalTextsAtLevel: 0, strongComprehensionTexts: 0,
            coreVocabTotal: 0, coreVocabKnown: 0,
            grammarTopicsAtLevel: 0, grammarTopicsMastered: 0)
        #expect(r.overall == 0)
        #expect(!r.isReady)
    }

    @Test func blockersNameWeakAreas() {
        let r = LevelReadinessModel.readiness(
            level: .a2, totalTextsAtLevel: 10, strongComprehensionTexts: 9,
            coreVocabTotal: 100, coreVocabKnown: 30,
            grammarTopicsAtLevel: 5, grammarTopicsMastered: 5)
        #expect(r.blockers.count == 1)
        #expect(r.blockers[0].contains("vocabulary"))
    }
}
