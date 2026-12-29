import Foundation
import SwiftData
import LanguageCore
import SRSKit
import PackKit
import PracticeKit

/// Computes grammar-topic mastery for every topic the learner has encountered, from drill logs,
/// grammar cards and finished texts. Derived, never stored: rebuild from source records.
@MainActor struct GrammarMasteryModel {
    /// topicID -> mastery (0.0 to 1.0)
    let mastery: [String: Double]

    init(model: AppModel, store: RememberStore, now: Date = .now) {
        let drillLogs = store.allDrillLogs()
        let cards = store.allCards()
        let progress = store.progressByText()
        let schedules = store.allSchedules()
        let scheduler = FSRSScheduler(parameters: model.prefs.fsrs)

        // Group drill outcomes by grammar topic, and track when each was last practiced.
        var topicDrills: [String: [DrillOutcome]] = [:]
        var topicLastPracticed: [String: Date] = [:]
        for log in drillLogs {
            guard let text = model.text(log.textID),
                  let drill = text.drill(key: log.drillKey),
                  !drill.topic.isEmpty,
                  let outcome = DrillOutcome(rawValue: log.outcome) else { continue }
            topicDrills[drill.topic, default: []].append(outcome)
            if topicLastPracticed[drill.topic].map({ log.at > $0 }) ?? true {
                topicLastPracticed[drill.topic] = log.at
            }
        }

        // Grammar cards and their FSRS retrievability.
        var topicCardRetrievability: [String: Double] = [:]
        for card in cards where card.isActive && card.kind == ItemKind.grammar.rawValue && !card.grammarID.isEmpty {
            guard let schedule = schedules[card.itemKey], schedule.reps > 0 else { continue }
            let elapsedDays = schedule.lastReviewedAt.map {
                max(0, now.timeIntervalSince($0) / 86_400)
            } ?? 0
            let r = scheduler.retrievability(elapsedDays: elapsedDays, stability: schedule.stability)
            if topicCardRetrievability[card.grammarID].map({ r > $0 }) ?? true {
                topicCardRetrievability[card.grammarID] = r
            }
        }

        // Topics introduced by texts the learner finished.
        var introducedTopics = Set<String>()
        for p in progress.values where p.finishedAt != nil {
            introducedTopics.formUnion(model.introduces(p.textID))
        }

        // Compute mastery for every topic with any signal.
        let allTopics = Set(topicDrills.keys)
            .union(topicCardRetrievability.keys)
            .union(introducedTopics)

        var result: [String: Double] = [:]
        for topicID in allTopics {
            let daysSince = topicLastPracticed[topicID].map {
                max(0, now.timeIntervalSince($0) / 86_400)
            }
            result[topicID] = GrammarMastery.mastery(
                drillOutcomes: topicDrills[topicID] ?? [],
                cardRetrievability: topicCardRetrievability[topicID],
                daysSinceLastPractice: daysSince,
                introduced: introducedTopics.contains(topicID)
            )
        }

        mastery = result
    }

    func mastery(of topicID: String) -> Double {
        mastery[topicID] ?? 0
    }

    /// Topics at or above the mastered threshold.
    var masteredTopics: Set<String> {
        Set(mastery.filter { GrammarMastery.isMastered($0.value) }.map(\.key))
    }

    /// Topics encountered or practiced but not yet mastered.
    var weakTopics: Set<String> {
        Set(mastery.filter { $0.value > 0 && !GrammarMastery.isMastered($0.value) }.map(\.key))
    }
}
