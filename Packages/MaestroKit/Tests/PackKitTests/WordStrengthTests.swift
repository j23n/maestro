import Foundation
import Testing
@testable import PackKit

@Suite struct WordStrengthTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    // MARK: Reading strength

    @Test func readingStrengthNoTexts() {
        #expect(WordStrengthModel.readingStrength(textDates: [], now: now) == 0)
    }

    @Test func readingStrengthOneRecentText() {
        let strength = WordStrengthModel.readingStrength(textDates: [now], now: now)
        #expect(strength == WordStrengthModel.baseReadingStrength)
    }

    @Test func readingStrengthDecaysOverTime() {
        let recent = WordStrengthModel.readingStrength(
            textDates: [now], now: now)
        let old = WordStrengthModel.readingStrength(
            textDates: [now.addingTimeInterval(-30 * 86_400)], now: now)
        #expect(recent > old)
        // After one half-life, the contribution halves.
        #expect(abs(old - WordStrengthModel.baseReadingStrength * 0.5) < 0.001)
    }

    @Test func readingStrengthReinforcementBonus() {
        let oneText = WordStrengthModel.readingStrength(textDates: [now], now: now)
        let twoTexts = WordStrengthModel.readingStrength(textDates: [now, now], now: now)
        let fourTexts = WordStrengthModel.readingStrength(
            textDates: [now, now, now, now], now: now)
        #expect(twoTexts > oneText)
        #expect(fourTexts > twoTexts)
    }

    @Test func readingStrengthCappedAtMaximum() {
        let manyTexts = Array(repeating: now, count: 20)
        let strength = WordStrengthModel.readingStrength(textDates: manyTexts, now: now)
        #expect(strength <= WordStrengthModel.maxReadingStrength)
    }

    // MARK: Lookup boost

    @Test func lookupBoostNoLookups() {
        #expect(WordStrengthModel.lookupBoost(lookupDates: [], now: now) == 0)
    }

    @Test func lookupBoostRecent() {
        let boost = WordStrengthModel.lookupBoost(lookupDates: [now], now: now)
        #expect(boost == WordStrengthModel.lookupBoostValue)
    }

    @Test func lookupBoostDecays() {
        let recent = WordStrengthModel.lookupBoost(lookupDates: [now], now: now)
        let old = WordStrengthModel.lookupBoost(
            lookupDates: [now.addingTimeInterval(-7 * 86_400)], now: now)
        #expect(recent > old)
        #expect(abs(old - WordStrengthModel.lookupBoostValue * 0.5) < 0.001)
    }

    @Test func lookupBoostUsesMostRecent() {
        let dates = [now.addingTimeInterval(-100 * 86_400), now]
        let boost = WordStrengthModel.lookupBoost(lookupDates: dates, now: now)
        #expect(boost == WordStrengthModel.lookupBoostValue)
    }

    // MARK: Drill adjustment

    @Test func drillAdjustmentNoOutcomes() {
        #expect(WordStrengthModel.drillAdjustment(outcomes: []) == 0)
    }

    @Test func drillAdjustmentFirstTryBoosts() {
        let adjustment = WordStrengthModel.drillAdjustment(outcomes: [.firstTry])
        #expect(adjustment == WordStrengthModel.firstTryBoost)
    }

    @Test func drillAdjustmentHintsPenalize() {
        let afterHint = WordStrengthModel.drillAdjustment(outcomes: [.afterHint])
        let shown = WordStrengthModel.drillAdjustment(outcomes: [.shown])
        #expect(afterHint == WordStrengthModel.afterHintPenalty)
        #expect(shown == WordStrengthModel.shownPenalty)
        #expect(shown < afterHint)
    }

    @Test func drillAdjustmentOnlyLastFiveCount() {
        let tenFirstTry = Array(repeating: DrillOutcome.firstTry, count: 10)
        let adjustment = WordStrengthModel.drillAdjustment(outcomes: tenFirstTry)
        // Only the last 5 count.
        #expect(adjustment == WordStrengthModel.firstTryBoost * 5)
    }

    @Test func drillAdjustmentFloored() {
        let tenShown = Array(repeating: DrillOutcome.shown, count: 10)
        let adjustment = WordStrengthModel.drillAdjustment(outcomes: tenShown)
        #expect(adjustment >= WordStrengthModel.minDrillAdjustment)
    }

    // MARK: Combined strength

    @Test func combinedTakesStrongerBase() {
        let cardStrong = WordStrength(cardRetrievability: 0.9, readingStrength: 0.3)
        let readingStrong = WordStrength(cardRetrievability: 0.2, readingStrength: 0.7)
        #expect(cardStrong.combined == 0.9)
        #expect(readingStrong.combined == 0.7)
    }

    @Test func combinedAddsBoosts() {
        let s = WordStrength(readingStrength: 0.5, lookupBoost: 0.1, drillAdjustment: 0.1)
        #expect(abs(s.combined - 0.7) < 0.001)
    }

    @Test func combinedClampsToZeroOne() {
        let high = WordStrength(cardRetrievability: 0.95, lookupBoost: 0.1, drillAdjustment: 0.1)
        #expect(high.combined == 1.0)
        let low = WordStrength(readingStrength: 0.1, drillAdjustment: -0.3)
        #expect(low.combined == 0.0)
    }

    @Test func isKnownThreshold() {
        #expect(WordStrength(readingStrength: 0.5).isKnown)
        #expect(!WordStrength(readingStrength: 0.49).isKnown)
        #expect(WordStrength(cardRetrievability: 0.8).isKnown)
        #expect(!WordStrength().isKnown)
    }

    // MARK: DrillOutcome

    @Test func drillOutcomeFromRawValue() {
        #expect(DrillOutcome(rawValue: "firstTry") == .firstTry)
        #expect(DrillOutcome(rawValue: "afterHint") == .afterHint)
        #expect(DrillOutcome(rawValue: "shown") == .shown)
        #expect(DrillOutcome(rawValue: "unknown") == nil)
    }
}
