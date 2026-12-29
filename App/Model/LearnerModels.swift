import Foundation
import SwiftData
import LanguageCore

// Learner data (HANDOFF.md 5.1). CloudKit rules: no unique attributes, every property optional or
// defaulted, never rename, delete or retype a property once the schema is in Production.

/// A kept item. Synced.
@Model final class Card {
    var id: UUID = UUID()
    var itemKey: String = ""
    var kind: String = "word"
    var lemmaID: String = ""
    var senseID: String = ""
    var formTag: String = ""
    var grammarID: String = ""
    var phraseFunctionID: String = ""
    var surface: String = ""
    var sourceTextID: String = ""
    var sourceSentenceID: String = ""
    var sentenceText: String = ""
    var sentenceTranslation: String = ""
    var highlightRanges: String = ""
    var createdAt: Date = Date.now
    var deletedAt: Date? = nil
    var restoredAt: Date? = nil
    /// The item's language (HANDOFF.md 5.3), from its IDs. Records from before German default to Italian.
    var language: String = "it"

    init(itemKey: String, kind: String) {
        self.itemKey = itemKey
        self.kind = kind
        self.language = Language.of(itemKey: itemKey)?.rawValue ?? ""
    }

    var isActive: Bool {
        guard let deletedAt else { return true }
        guard let restoredAt else { return false }
        return restoredAt > deletedAt
    }
}

/// One review. Synced, append-only, the source of truth for the schedule.
@Model final class ReviewLog {
    var id: UUID = UUID()
    var itemKey: String = ""
    var cardID: UUID = UUID()
    var reviewedAt: Date = Date.now
    var tzOffsetMinutes: Int = 0
    var rating: Int = 0
    var durationMs: Int = 0
    var deviceID: String = ""

    init(itemKey: String, cardID: UUID, reviewedAt: Date, tzOffsetMinutes: Int, rating: Int, durationMs: Int,
         deviceID: String) {
        self.itemKey = itemKey
        self.cardID = cardID
        self.reviewedAt = reviewedAt
        self.tzOffsetMinutes = tzOffsetMinutes
        self.rating = rating
        self.durationMs = durationMs
        self.deviceID = deviceID
    }
}

/// Reading progress per text. Synced.
@Model final class TextProgress {
    var id: UUID = UUID()
    var textID: String = ""
    var position: Double = 0
    var maxFractionRead: Double = 0
    var finishedAt: Date? = nil
    var answersJSON: String = ""
    var updatedAt: Date = Date.now      // when the position was last set
    var createdAt: Date = Date.now      // the merge pass keeps the oldest record
    /// The text's language, from its ID (HANDOFF.md 5.3).
    var language: String = "it"

    /// How far into a text counts as having begun it.
    static let begun = 0.02

    init(textID: String) {
        self.textID = textID
        self.language = Language.of(id: textID)?.rawValue ?? ""
    }
}

/// Dictionary history. Synced, capped at 200.
@Model final class LookupEntry {
    var id: UUID = UUID()
    var query: String = ""
    var lemmaID: String = ""
    var lookedUpAt: Date = Date.now
    /// The dictionary it was looked up in (HANDOFF.md 5.3).
    var language: String = "it"

    init(query: String, lemmaID: String, language: Language) {
        self.query = query
        self.lemmaID = lemmaID
        self.language = language.rawValue
    }
}

/// The FSRS schedule of one item, rebuilt from review logs. Local only (cloudKitDatabase: .none).
@Model final class ScheduleState {
    var itemKey: String = ""
    var state: Int = 0
    var step: Int = 0
    var stability: Double = 0
    var difficulty: Double = 0
    var reps: Int = 0
    var lapses: Int = 0
    var scheduledDays: Int = 0
    var lastReviewedAt: Date? = nil
    var lastTZOffsetMinutes: Int = 0
    var due: Date = Date.now
    var parametersVersion: Int = 0
    var logCount: Int = 0

    init(itemKey: String) {
        self.itemKey = itemKey
    }
}

/// How one drill of Practise ended (HANDOFF.md 3.9), for what Remember lists from practice. Append-only, and kept on
/// this device for now (cloudKitDatabase: .none): syncing it needs its record type in CloudKit's
/// Production schema first. Drills are found again by their stable `drillKey`, never their `d<n>` ID.
@Model final class DrillLog {
    var id: UUID = UUID()
    var textID: String = ""
    var drillKey: String = ""
    var strand: String = ""
    /// firstTry, afterHint or shown (PracticeKit's `Outcome`).
    var outcome: String = ""
    var at: Date = Date.now
    var tzOffsetMinutes: Int = 0
    var deviceID: String = ""
    var language: String = "it"

    init(textID: String, drillKey: String, strand: String, outcome: String, at: Date, deviceID: String) {
        self.textID = textID
        self.drillKey = drillKey
        self.strand = strand
        self.outcome = outcome
        self.at = at
        self.tzOffsetMinutes = TimeZone.current.secondsFromGMT(for: at) / 60
        self.deviceID = deviceID
        self.language = Language.of(id: textID)?.rawValue ?? "it"
    }
}

/// A step the learner finished with a text, or a part of Practise they skipped (HANDOFF.md 3.11).
/// Append-only, and local for now, like `DrillLog`.
@Model final class StepLog {
    var id: UUID = UUID()
    var textID: String = ""
    /// PracticeKit's `TextStep`.
    var step: String = ""
    var skipped: Bool = false
    var at: Date = Date.now
    var tzOffsetMinutes: Int = 0
    var deviceID: String = ""
    var language: String = "it"

    init(textID: String, step: String, skipped: Bool, at: Date, deviceID: String) {
        self.textID = textID
        self.step = step
        self.skipped = skipped
        self.at = at
        self.tzOffsetMinutes = TimeZone.current.secondsFromGMT(for: at) / 60
        self.deviceID = deviceID
        self.language = Language.of(id: textID)?.rawValue ?? "it"
    }
}

/// "Got it" on the page of an item from practice (HANDOFF.md 3.4): misses before `at` no
/// longer list the page. Local only, like the drill logs the list is worked out from.
@Model final class RevisitDismissal {
    /// `ReferencePage.key`, such as "grammar|imperfetto".
    var pageKey: String = ""
    var at: Date = Date.now

    init(pageKey: String, at: Date) {
        self.pageKey = pageKey
        self.at = at
    }
}

/// Grammar topic mastery, derived from drill outcomes and card reviews. Local only
/// (cloudKitDatabase: .none), like `DrillLog`: syncing it needs its record type in CloudKit's
/// Production schema first. The mastery level is a cache, rebuilt from the source records.
@Model final class GrammarProgress {
    var topicID: String = ""
    var language: String = "it"
    /// First text that introduced this topic to the learner.
    var introducedAt: Date? = nil
    /// Number of drills attempted on this topic.
    var practicedCount: Int = 0
    /// Number of drills right on the first try.
    var firstTryCount: Int = 0
    /// When this topic was last practiced.
    var lastPracticedAt: Date? = nil
    /// Computed mastery level, 0.0 to 1.0. Rebuilt from drill logs and cards.
    var masteryLevel: Double = 0
    /// When mastery was last computed.
    var computedAt: Date = Date.now

    init(topicID: String, language: String) {
        self.topicID = topicID
        self.language = language
    }
}

enum LearnerSchema {
    static var synced: [any PersistentModel.Type] { [Card.self, ReviewLog.self, TextProgress.self, LookupEntry.self] }
    static var local: [any PersistentModel.Type] { [ScheduleState.self, DrillLog.self, StepLog.self, RevisitDismissal.self, GrammarProgress.self] }

    /// Two stores: the synced one in the CloudKit private database (when the app is signed with the
    /// iCloud entitlement; otherwise local), and a local one for the schedule cache, drill and
    /// step logs and dismissals, never synced.
    @MainActor static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let all = Schema(synced + local)
        let syncedStore = ModelConfiguration("Learner", schema: Schema(synced), isStoredInMemoryOnly: inMemory,
                                             cloudKitDatabase: inMemory ? .none : .automatic)
        let localStore = ModelConfiguration("Schedule", schema: Schema(local), isStoredInMemoryOnly: inMemory,
                                            cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: all, configurations: syncedStore, localStore)
        } catch {
            // CloudKit can refuse the store (no iCloud account in a test environment, say): fall back to
            // local storage rather than not launching.
            let fallback = ModelConfiguration("Learner", schema: Schema(synced), isStoredInMemoryOnly: inMemory,
                                              cloudKitDatabase: .none)
            do {
                return try ModelContainer(for: all, configurations: fallback, localStore)
            } catch {
                // Last resort: an in-memory store, so the app still opens and reads.
                do {
                    return try ModelContainer(for: all, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
                } catch {
                    fatalError("Can't create even an in-memory store: \(error)")
                }
            }
        }
    }
}
