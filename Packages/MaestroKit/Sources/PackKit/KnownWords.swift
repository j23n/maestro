import Foundation

/// Known % and "good fit" (HANDOFF.md 3.5, 5.1). Known % is the share of a text's running words the learner
/// knows; 90 to 97% is a good fit for comfortable reading.
public enum KnownWords {
    public static let goodFit: ClosedRange<Double> = 0.90...0.97

    /// A word at this strength (PracticeKit's `WordStrength`) or above counts as known.
    public static let knownStrength = 0.5

    /// How much of a word counts as known: all of it from `knownStrength` on, and part of it below.
    public static func credit(strength: Double) -> Double {
        min(max(strength / knownStrength, 0), 1)
    }

    /// The share of a text's running words the learner knows.
    /// - Parameters:
    ///   - lemmaCounts: lemma -> count of running words in the text.
    ///   - baseline: lemmas every reader at the learner's level knows.
    ///   - strengths: lemma -> strength, for the lemmas the learner has met.
    public static func fraction(lemmaCounts: [String: Int], baseline: Set<String>, strengths: [String: Double]) -> Double {
        var total = 0
        var known = 0.0
        for (lemma, count) in lemmaCounts {
            total += count
            known += Double(count) * (baseline.contains(lemma) ? 1 : credit(strength: strengths[lemma] ?? 0))
        }
        return total > 0 ? known / Double(total) : 0
    }
}
