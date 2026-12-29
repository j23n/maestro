import Foundation
import LanguageCore

/// Known % and "good fit" (HANDOFF.md 3.5, 5.1). Known % is the share of running words whose lemma
/// the learner knows; 90 to 97% is a good fit for comfortable reading.
public enum KnownWords {
    public static let goodFit: ClosedRange<Double> = 0.90...0.97

    /// lemma -> count of running words in a text.
    public static func fraction(lemmaCounts: [String: Int], known: Set<String>) -> Double {
        let total = lemmaCounts.values.reduce(0, +)
        guard total > 0 else { return 0 }
        let knownCount = lemmaCounts.reduce(0) { $0 + (known.contains($1.key) ? $1.value : 0) }
        return Double(knownCount) / Double(total)
    }

    /// Lemmas that count as known: kept items, plus lemmas seen in at least `minTexts` finished texts,
    /// plus a baseline (for example the core vocabulary below the learner's level).
    public static func knownLemmas(kept: Set<String>, finishedTexts: [[String: Int]], baseline: Set<String> = [],
                                   minTexts: Int = 2) -> Set<String> {
        var seen: [String: Int] = [:]
        for text in finishedTexts {
            for lemma in text.keys { seen[lemma, default: 0] += 1 }
        }
        let fromReading = Set(seen.filter { $0.value >= minTexts }.keys)
        return kept.union(fromReading).union(baseline)
    }

    // MARK: Frequency-weighted Known %

    /// Weight of a lemma in Known %, by its frequency rank relative to the learner's level plan.
    /// Words at or below `knownRank` are fully expected (weight 1.0); words between `knownRank` and
    /// `coreRank` are learning targets (weight 0.7); words above `coreRank` are bonus (weight 0.3).
    /// A lemma with no frequency rank counts as bonus vocabulary.
    public static func weight(rank: Int?, plan: LevelPlan) -> Double {
        guard let rank else { return 0.3 }
        if rank <= plan.knownRank { return 1.0 }
        if rank <= plan.coreRank { return 0.7 }
        return 0.3
    }

    /// Frequency-weighted Known %: each running word contributes its lemma's frequency weight
    /// when known, so a text of common words the learner knows scores higher than one of rare words.
    public static func weightedFraction(lemmaCounts: [String: Int], known: Set<String>,
                                        ranks: [String: Int], plan: LevelPlan) -> Double {
        var weightedKnown = 0.0
        var weightedTotal = 0.0
        for (lemma, count) in lemmaCounts {
            let w = weight(rank: ranks[lemma], plan: plan)
            weightedTotal += Double(count) * w
            if known.contains(lemma) {
                weightedKnown += Double(count) * w
            }
        }
        guard weightedTotal > 0 else { return 0 }
        return weightedKnown / weightedTotal
    }

    // MARK: Strength-based Known %

    /// Strength-weighted Known %: each running word contributes its lemma's knowledge strength
    /// (0.0 to 1.0) rather than a binary known/unknown, so a word the learner is unsure about
    /// counts partially.
    public static func strengthFraction(lemmaCounts: [String: Int], strengths: [String: Double]) -> Double {
        let total = lemmaCounts.values.reduce(0, +)
        guard total > 0 else { return 0 }
        var knownCount = 0.0
        for (lemma, count) in lemmaCounts {
            knownCount += Double(count) * (strengths[lemma] ?? 0)
        }
        return knownCount / Double(total)
    }
}
