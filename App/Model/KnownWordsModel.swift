import Foundation
import SwiftData
import PackKit

/// Known % per text (HANDOFF.md 3.5, 5.1): from the packs' lemma counts, the learner's active
/// Word and Verb form cards, and the texts they finished. Also computes a frequency-weighted
/// variant that counts common words more than rare ones.
@MainActor struct KnownWordsModel {
    let fractions: [String: Double]
    /// Frequency-weighted Known %: common words count more than rare ones.
    let weightedFractions: [String: Double]

    init(model: AppModel, cards: [Card], progress: [TextProgress]) {
        let kept = Set(cards.filter { $0.isActive && !$0.lemmaID.isEmpty }.map(\.lemmaID))
        let finishedIDs = Set(progress.filter { $0.finishedAt != nil }.map(\.textID))
        let finished = finishedIDs.compactMap { model.textLemmas[$0] }
        let known = KnownWords.knownLemmas(kept: kept, finishedTexts: finished, baseline: Self.functionWords(model))

        let plan = LevelPlan.plan(for: model.prefs.learnerLevel)
        let allLemmas = Set(model.textLemmas.values.flatMap { $0.keys })
        var ranks: [String: Int] = [:]
        if let content = model.content {
            for lemma in allLemmas {
                if let rank = content.frequencyRank(lemma) { ranks[lemma] = rank }
            }
        }

        var result: [String: Double] = [:]
        var weightedResult: [String: Double] = [:]
        for (textID, counts) in model.textLemmas {
            result[textID] = KnownWords.fraction(lemmaCounts: counts, known: known)
            weightedResult[textID] = KnownWords.weightedFraction(
                lemmaCounts: counts, known: known, ranks: ranks, plan: plan)
        }
        fractions = result
        weightedFractions = weightedResult
    }

    /// Until frequency lists land (HANDOFF.md 9), articles, prepositions, pronouns and
    /// conjunctions count as known, so a beginner's Known % isn't dominated by "il" and "di".
    static func functionWords(_ model: AppModel) -> Set<String> {
        var set = Set<String>()
        for counts in model.textLemmas.values {
            for lemma in counts.keys {
                let pos = lemma.split(separator: ":").dropFirst(2).first.map(String.init) ?? ""
                if ["art", "prep", "pron", "conj", "det"].contains(pos) { set.insert(lemma) }
            }
        }
        return set
    }

    func percent(_ textID: String) -> Int? {
        fractions[textID].map { Int(($0 * 100).rounded()) }
    }

    func weightedPercent(_ textID: String) -> Int? {
        weightedFractions[textID].map { Int(($0 * 100).rounded()) }
    }
}
