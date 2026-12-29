import Foundation
import SwiftData
import LanguageCore
import LexiconKit
import SRSKit
import PackKit
import PracticeKit

/// Computes word strength for every lemma the learner has encountered, from cards, schedules,
/// reading progress, lookups and drill logs. Derived, never stored: rebuild from source records.
@MainActor struct LemmaStrengthModel {
    /// lemmaID -> strength
    let strengths: [String: WordStrength]

    init(model: AppModel, cards: [Card], schedules: [String: Schedule], progress: [TextProgress],
         lookups: [LookupEntry], drillLogs: [DrillLog], now: Date = .now) {
        let scheduler = FSRSScheduler(parameters: model.prefs.fsrs)
        var allLemmas = Set<String>()

        // From active cards with a lemma.
        let cardLemmas = Dictionary(grouping: cards.filter { $0.isActive && !$0.lemmaID.isEmpty }, by: \.lemmaID)
        allLemmas.formUnion(cardLemmas.keys)

        // From finished texts: which lemmas appeared, and when each text was finished.
        var lemmaTextDates: [String: [Date]] = [:]
        for p in progress {
            guard let finishedAt = p.finishedAt, let lemmas = model.textLemmas[p.textID] else { continue }
            for lemma in lemmas.keys {
                lemmaTextDates[lemma, default: []].append(finishedAt)
                allLemmas.insert(lemma)
            }
        }

        // From dictionary lookups.
        var lemmaLookupDates: [String: [Date]] = [:]
        for entry in lookups where !entry.lemmaID.isEmpty {
            lemmaLookupDates[entry.lemmaID, default: []].append(entry.lookedUpAt)
            allLemmas.insert(entry.lemmaID)
        }

        // From drill logs: map each drill to its lemma through the text's drill data.
        var lemmaDrillOutcomes: [String: [DrillOutcome]] = [:]
        for log in drillLogs {
            guard let text = model.text(log.textID),
                  let drill = text.drill(key: log.drillKey),
                  let lemmaID = drill.lemma, !lemmaID.isEmpty,
                  let outcome = DrillOutcome(rawValue: log.outcome) else { continue }
            lemmaDrillOutcomes[lemmaID, default: []].append(outcome)
            allLemmas.insert(lemmaID)
        }

        // Compute strength for each lemma.
        var result: [String: WordStrength] = [:]
        for lemmaID in allLemmas {
            // Card retrievability: the best (most recently reviewed) active card for this lemma.
            var cardRetrievability: Double?
            for card in cardLemmas[lemmaID] ?? [] {
                guard let schedule = schedules[card.itemKey], schedule.reps > 0 else { continue }
                let elapsedDays = schedule.lastReviewedAt.map {
                    max(0, now.timeIntervalSince($0) / 86_400)
                } ?? 0
                let r = scheduler.retrievability(elapsedDays: elapsedDays, stability: schedule.stability)
                if cardRetrievability.map({ r > $0 }) ?? true { cardRetrievability = r }
            }

            result[lemmaID] = WordStrength(
                cardRetrievability: cardRetrievability,
                readingStrength: WordStrengthModel.readingStrength(
                    textDates: lemmaTextDates[lemmaID] ?? [], now: now),
                lookupBoost: WordStrengthModel.lookupBoost(
                    lookupDates: lemmaLookupDates[lemmaID] ?? [], now: now),
                drillAdjustment: WordStrengthModel.drillAdjustment(
                    outcomes: lemmaDrillOutcomes[lemmaID] ?? [])
            )
        }

        strengths = result
    }

    /// Lemmas at or above a strength threshold (default 0.5: better than even odds of recall).
    func knownLemmas(threshold: Double = 0.5) -> Set<String> {
        Set(strengths.filter { $0.value.combined >= threshold }.map(\.key))
    }

    /// Lemmas whose strength is decaying: above zero but below the known threshold.
    func decayingLemmas() -> Set<String> {
        Set(strengths.filter { $0.value.combined > 0.1 && $0.value.combined < 0.5 }.map(\.key))
    }

    /// The combined strength of one lemma, 0.0 when there are no signals for it.
    func strength(of lemmaID: String) -> Double {
        strengths[lemmaID]?.combined ?? 0
    }

    /// lemmaID -> combined strength, for KnownWords.strengthFraction.
    var combinedStrengths: [String: Double] {
        strengths.mapValues(\.combined)
    }
}
