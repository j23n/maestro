import Foundation

/// How well the learner knows a grammar topic, 0 to 1, from their drills on it and their Grammar card
/// (HANDOFF.md 5.1). Pure and deterministic.
public enum GrammarMastery {
    /// A topic counts as mastered from here on: two drills right on the first try are enough.
    public static let masteredThreshold = 0.6
    /// Only the latest drills count.
    public static let recentDrills = 10
    /// How long it takes for what the drills showed to halve, in days.
    public static let decayHalfLifeDays = 180.0
    /// What a card counts for: recalling a rule says less than using it.
    public static let cardWeight = 0.8

    /// - Parameters:
    ///   - drillOutcomes: how the drills on this topic ended, oldest first.
    ///   - daysSinceLastDrill: days since the latest of them.
    ///   - cardRetrievability: how likely the learner is to recall the topic's Grammar card now; nil without a
    ///     card, or while it's still being learned.
    public static func mastery(drillOutcomes: [Outcome], daysSinceLastDrill: Double = 0, cardRetrievability: Double? = nil) -> Double {
        let recent = drillOutcomes.suffix(recentDrills)
        // The extra drill keeps a single lucky answer from counting as mastery.
        let right = Double(recent.filter { $0 == .firstTry }.count) / Double(recent.count + 1)
        let drills = right * pow(0.5, max(0, daysSinceLastDrill) / decayHalfLifeDays)
        return max(drills, (cardRetrievability ?? 0) * cardWeight)
    }

    public static func isMastered(_ mastery: Double) -> Bool { mastery >= masteredThreshold }
}
