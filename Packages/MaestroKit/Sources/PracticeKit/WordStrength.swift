import Foundation
import PackKit

/// A lemma's knowledge strength, from the signals the app has about it. All fields are inputs;
/// `combined` is the single 0.0-to-1.0 probability-of-recall estimate the rest of the app uses.
public struct WordStrength: Sendable, Hashable {
    /// FSRS retrievability for a carded word: the probability of recall right now, from the
    /// scheduler. Nil when the lemma has no active card with reviews.
    public let cardRetrievability: Double?
    /// Strength from reading exposure: finished texts containing the lemma, decaying over time.
    public let readingStrength: Double
    /// What `readingStrength` was right after the latest of those texts, before it began to decay.
    public let peakReadingStrength: Double
    /// Boost from dictionary lookups, decaying over time.
    public let lookupBoost: Double
    /// Adjustment from drill outcomes: firstTry boosts, hints and shown answers reduce.
    public let drillAdjustment: Double

    public init(cardRetrievability: Double? = nil, readingStrength: Double = 0, peakReadingStrength: Double? = nil,
                lookupBoost: Double = 0, drillAdjustment: Double = 0) {
        self.cardRetrievability = cardRetrievability
        self.readingStrength = readingStrength
        self.peakReadingStrength = peakReadingStrength ?? readingStrength
        self.lookupBoost = lookupBoost
        self.drillAdjustment = drillAdjustment
    }

    /// Combined strength: the stronger of card retrievability and reading exposure, plus the
    /// lookup and drill adjustments, clamped to 0...1.
    public var combined: Double {
        let base = max(cardRetrievability ?? 0, readingStrength)
        return min(max(base + lookupBoost + drillAdjustment, 0), 1)
    }

    /// Whether this lemma counts as known for Known % purposes (better than even odds of recall).
    public var isKnown: Bool { combined >= KnownWords.knownStrength }

    /// Whether the learner knew this lemma and is forgetting it: reading or a review once made it known, and
    /// it no longer is. A lemma that was never known isn't fading, however weak it is.
    public var isFading: Bool {
        !isKnown && (cardRetrievability != nil || peakReadingStrength + drillAdjustment >= KnownWords.knownStrength)
    }
}

/// Computes the inputs to a lemma's word strength from learner data. Pure and deterministic, so
/// every device derives the same strength from the same records.
public enum WordStrengthModel {
    /// Half-life for reading-exposure decay, in days. After this long without reinforcement,
    /// a text's contribution to reading strength halves.
    public static let readingHalfLifeDays = 30.0
    /// Half-life for the lookup boost, in days.
    public static let lookupHalfLifeDays = 7.0
    /// Base strength from seeing a lemma in one finished text.
    public static let baseReadingStrength = 0.3
    /// Additional strength per extra finished text containing the lemma (reinforcement), up to
    /// three extra texts.
    public static let perTextBonus = 0.15
    /// Maximum reading strength from exposure alone, so reading never substitutes for review.
    public static let maxReadingStrength = 0.8
    /// Boost from a dictionary lookup.
    public static let lookupBoostValue = 0.1
    /// Drill outcome adjustments.
    public static let firstTryBoost = 0.1
    public static let afterHintPenalty = -0.05
    public static let shownPenalty = -0.1
    /// Floor on the total drill adjustment, so a run of bad drills can't zero out a known word.
    public static let minDrillAdjustment = -0.3

    /// Reading-exposure strength for a lemma: the sum of each finished text's decayed
    /// contribution, plus a reinforcement bonus for seeing the lemma in several texts.
    /// - Parameters:
    ///   - textDates: when each finished text containing this lemma was completed
    ///   - now: the reference date
    public static func readingStrength(textDates: [Date], now: Date) -> Double {
        guard !textDates.isEmpty else { return 0 }
        var total = 0.0
        for date in textDates {
            let days = max(0, now.timeIntervalSince(date) / 86_400)
            let decay = pow(0.5, days / readingHalfLifeDays)
            total += baseReadingStrength * decay
        }
        let reinforcement = Double(min(textDates.count - 1, 3)) * perTextBonus
        return min(total + reinforcement, maxReadingStrength)
    }

    /// Reading strength right after the latest text, from which it decays.
    public static func peakReadingStrength(textDates: [Date]) -> Double {
        textDates.max().map { readingStrength(textDates: textDates, now: $0) } ?? 0
    }

    /// Lookup boost for a lemma, from its most recent lookup, decaying over time.
    public static func lookupBoost(lookupDates: [Date], now: Date) -> Double {
        guard let mostRecent = lookupDates.max() else { return 0 }
        let days = max(0, now.timeIntervalSince(mostRecent) / 86_400)
        let decay = pow(0.5, days / lookupHalfLifeDays)
        return lookupBoostValue * decay
    }

    /// Drill adjustment for a lemma, from its recent drill outcomes (oldest first). Only the
    /// last five outcomes count, and the total is floored so it can't erase other signals.
    public static func drillAdjustment(outcomes: [Outcome]) -> Double {
        var adjustment = 0.0
        for outcome in outcomes.suffix(5) {
            switch outcome {
            case .firstTry: adjustment += firstTryBoost
            case .afterHint: adjustment += afterHintPenalty
            case .shown: adjustment += shownPenalty
            }
        }
        return max(adjustment, minDrillAdjustment)
    }
}
