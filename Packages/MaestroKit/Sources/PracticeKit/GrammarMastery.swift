import Foundation
import PackKit

/// Computes grammar-topic mastery from drill outcomes and card reviews. Pure and deterministic.
public enum GrammarMastery {
    /// A topic counts as mastered at this level.
    public static let masteredThreshold = 0.7
    /// Half-life for grammar mastery decay, in days, when the topic isn't practiced.
    public static let decayHalfLifeDays = 60.0

    /// Mastery for a grammar topic, 0.0 to 1.0.
    /// - Parameters:
    ///   - drillOutcomes: outcomes of drills on this topic, oldest first
    ///   - cardRetrievability: FSRS retrievability of the learner's grammar card for this topic,
    ///     when they keep one and it has reviews
    ///   - daysSinceLastPractice: days since the topic was last drilled; nil when never
    ///   - introduced: whether the learner finished a text that introduces this topic
    public static func mastery(drillOutcomes: [DrillOutcome], cardRetrievability: Double?,
                               daysSinceLastPractice: Double?, introduced: Bool) -> Double {
        var score = 0.0

        // Drill outcomes are the strongest signal: the first-try ratio over recent drills.
        if !drillOutcomes.isEmpty {
            let recent = drillOutcomes.suffix(10)
            let firstTryRatio = Double(recent.filter { $0 == .firstTry }.count) / Double(recent.count)
            score += firstTryRatio * 0.5
        }

        // A grammar card's retrievability is a second signal.
        if let retrievability = cardRetrievability {
            score = max(score, retrievability * 0.4)
        }

        // Finishing a text that introduces the topic means at least encountering it.
        if introduced {
            score = max(score, 0.2)
        }

        // Decay for time since the topic was last practiced.
        if let days = daysSinceLastPractice, days > 0 {
            score *= pow(0.5, days / decayHalfLifeDays)
        }

        return min(max(score, 0), 1)
    }

    public static func isMastered(_ mastery: Double) -> Bool {
        mastery >= masteredThreshold
    }
}
