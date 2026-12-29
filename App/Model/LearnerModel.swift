import Foundation
import LanguageCore
import LexiconKit
import PackKit
import PracticeKit
import SRSKit

/// What the learner knows in the active language: how strong each word they've met is, and the grammar topics
/// they've mastered (HANDOFF.md 5.1). Worked out from their records and never stored.
@MainActor struct LearnerModel {
    /// lemmaID -> strength, for the lemmas the learner has met.
    let strengths: [String: WordStrength]
    /// The grammar topics their drills and Grammar cards show they know.
    let masteredTopics: Set<String>
    /// The lemmas every reader at their level knows.
    private let baseline: Set<String>
    /// The strengths as numbers, for Known %.
    private let combined: [String: Double]
    private let textLemmas: [String: [String: Int]]

    init(model: AppModel, store: RememberStore, now: Date = .now) {
        let schedules = store.allSchedules()
        let scheduler = FSRSScheduler(parameters: model.prefs.fsrs)
        func days(since date: Date) -> Double { max(0, now.timeIntervalSince(date) / 86_400) }

        // The best card of each lemma and topic. A card being learned, or learned again after a lapse, doesn't
        // count: right after a miss its retrievability is high, and Remember is already bringing it back.
        var lemmaCards: [String: Double] = [:], topicCards: [String: Double] = [:]
        for card in store.allCards() where card.isActive && store.isActiveLanguage(card.itemKey) {
            guard let schedule = schedules[card.itemKey], schedule.state == .review,
                  let reviewed = schedule.lastReviewedAt else { continue }
            let recall = scheduler.retrievability(elapsedDays: days(since: reviewed), stability: schedule.stability)
            if card.kind == ItemKind.grammar.rawValue {
                topicCards[card.grammarID] = max(topicCards[card.grammarID] ?? 0, recall)
            } else if !card.lemmaID.isEmpty {
                lemmaCards[card.lemmaID] = max(lemmaCards[card.lemmaID] ?? 0, recall)
            }
        }

        var readings: [String: [Date]] = [:]
        for text in store.progressByText().values {
            guard let finished = text.finishedAt, let lemmas = model.textLemmas[text.textID] else { continue }
            for lemma in lemmas.keys { readings[lemma, default: []].append(finished) }
        }

        var lookups: [String: [Date]] = [:]
        for entry in store.allLookups() where entry.language == model.language.rawValue && !entry.lemmaID.isEmpty {
            lookups[entry.lemmaID, default: []].append(entry.lookedUpAt)
        }

        // Oldest first, as the store returns them.
        var lemmaDrills: [String: [Outcome]] = [:]
        var topicDrills: [String: (outcomes: [Outcome], last: Date)] = [:]
        for record in store.drillRecords(language: model.language) {
            guard let drill = model.text(record.textID)?.drill(key: record.drillKey) else { continue }
            if let lemma = drill.lemma, !lemma.isEmpty { lemmaDrills[lemma, default: []].append(record.outcome) }
            topicDrills[drill.topic, default: ([], record.at)].outcomes.append(record.outcome)
            topicDrills[drill.topic]?.last = record.at
        }

        var strengths: [String: WordStrength] = [:]
        for lemma in Set(lemmaCards.keys).union(readings.keys).union(lookups.keys).union(lemmaDrills.keys) {
            let dates = readings[lemma] ?? []
            strengths[lemma] = WordStrength(
                cardRetrievability: lemmaCards[lemma],
                readingStrength: WordStrengthModel.readingStrength(textDates: dates, now: now),
                peakReadingStrength: WordStrengthModel.peakReadingStrength(textDates: dates),
                lookupBoost: WordStrengthModel.lookupBoost(lookupDates: lookups[lemma] ?? [], now: now),
                drillAdjustment: WordStrengthModel.drillAdjustment(outcomes: lemmaDrills[lemma] ?? []))
        }
        self.strengths = strengths
        combined = strengths.mapValues(\.combined)

        masteredTopics = Set(Set(topicDrills.keys).union(topicCards.keys).filter { topic in
            let drills = topicDrills[topic]
            return GrammarMastery.isMastered(GrammarMastery.mastery(
                drillOutcomes: drills?.outcomes ?? [], daysSinceLastDrill: drills.map { days(since: $0.last) } ?? 0,
                cardRetrievability: topicCards[topic]))
        })
        baseline = model.knownBaseline
        textLemmas = model.textLemmas
    }

    /// Known % of a text, 0 to 1 (HANDOFF.md 3.5); nil for a text without lemma counts.
    func known(in textID: String) -> Double? {
        guard let counts = textLemmas[textID] else { return nil }
        return KnownWords.fraction(lemmaCounts: counts, baseline: baseline, strengths: combined)
    }

    /// The lemmas the learner knew and is forgetting.
    var fading: Set<String> {
        Set(strengths.filter { $0.value.isFading }.keys).subtracting(baseline)
    }
}
