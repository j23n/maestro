import Foundation
import SwiftData
import Testing
import LanguageCore
import PackKit
import PracticeKit
import SRSKit
@testable import Maestro

/// Which of the learner's records count toward what they know (HANDOFF.md 5.1).
@MainActor @Suite struct LearnerModelTests {
    let container = LearnerSchema.makeContainer(inMemory: true)
    let prefs = Preferences()
    let now = Date.now

    var store: RememberStore { RememberStore(context: container.mainContext, prefs: prefs, content: nil) }

    /// An app whose only text has the words casa, gatto and "il", and a drill on casa and the imperfetto.
    func model() throws -> AppModel {
        prefs.language = .it
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let pack = root.appendingPathComponent("it/packs/p")
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = """
        {"id": "p", "title": "P", "level": "A2", "formatVersion": 2, "version": 1, "language": "it", "translationLanguage": "en",
         "releases": [{"version": 1, "date": "2026-01-01", "note": "R"}],
         "texts": [{"id": "p-1", "order": 1, "title": "T", "level": "A2", "file": "p-1.json", "words": 4,
                    "lemmas": {"it:casa:n": 1, "it:gatto:n": 1, "it:il:art": 2}}]}
        """
        let text = """
        {"id": "p-1", "title": "T", "level": "A2", "collection": "p",
         "blocks": [{"type": "prose", "text": "Era tardi.", "sentences": [
           {"id": "s1", "r": [0, 10], "text": "Era tardi.", "translation": "It was late.", "tokens": []}]}],
         "questions": [],
         "drills": [{"id": "d1", "key": "k1", "kind": "gap", "recipe": "verb-gap", "topic": "imperfetto", "sentence": "s1",
                     "prompt": "", "strand": "grammar", "lemma": "it:casa:n"}]}
        """
        try Data(manifest.utf8).write(to: pack.appendingPathComponent("manifest.json"))
        try Data(text.utf8).write(to: pack.appendingPathComponent("p-1.json"))
        let model = AppModel(contentRoot: root, prefs: prefs)
        // Read now, while the file is there; the model keeps it.
        _ = try #require(model.text("p-1"))
        return model
    }

    func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }

    /// A card last reviewed today, with this schedule.
    func addCard(_ key: String, kind: ItemKind = .word, lemma: String = "", grammar: String = "", state: LearningState = .review,
                 deleted: Bool = false) {
        let card = Card(itemKey: key, kind: kind.rawValue)
        card.lemmaID = lemma
        card.grammarID = grammar
        card.deletedAt = deleted ? now : nil
        container.mainContext.insert(card)
        let schedule = ScheduleState(itemKey: key)
        schedule.state = state.rawValue
        schedule.stability = 30
        schedule.reps = 3
        schedule.lastReviewedAt = now
        container.mainContext.insert(schedule)
    }

    @Test func onlyKeptCardsPastLearningCount() throws {
        let model = try model()
        addCard("word|it:casa:n", lemma: "it:casa:n")
        addCard("word|it:gatto:n", lemma: "it:gatto:n", state: .relearning)
        addCard("word|it:cane:n", lemma: "it:cane:n", deleted: true)
        addCard("word|de:Haus:n", lemma: "de:Haus:n")
        addCard("grammar|passato-prossimo", kind: .grammar, grammar: "passato-prossimo")
        let learner = LearnerModel(model: model, store: store, now: now)
        #expect(Set(learner.strengths.keys) == ["it:casa:n"])
        #expect(learner.strengths["it:casa:n"]?.isKnown == true)
        #expect(learner.masteredTopics == ["passato-prossimo"])
        #expect(learner.known(in: "p-1") == 0.75, "casa, and the article twice")
    }

    @Test func drillsCountForTheirWordAndTopic() throws {
        let model = try model()
        let drill = try #require(model.text("p-1")?.drills?.first)
        store.recordDrill(textID: "p-1", drill: drill, outcome: .firstTry, at: days(1))
        #expect(LearnerModel(model: model, store: store, now: now).masteredTopics.isEmpty)
        store.recordDrill(textID: "p-1", drill: drill, outcome: .firstTry, at: now)
        let learner = LearnerModel(model: model, store: store, now: now)
        #expect(learner.masteredTopics == ["imperfetto"])
        #expect(abs((learner.strengths["it:casa:n"]?.drillAdjustment ?? 0) - 0.2) < 0.001)
    }

    @Test func wordsKnownFromATextReadLongAgoFade() throws {
        let model = try model()
        let drill = try #require(model.text("p-1")?.drills?.first)
        for _ in 0..<2 { store.recordDrill(textID: "p-1", drill: drill, outcome: .firstTry, at: days(60)) }
        let progress = TextProgress(textID: "p-1")
        progress.finishedAt = days(60)
        container.mainContext.insert(progress)
        // Read once: only casa, which was drilled too, was ever known. The article is always known.
        #expect(LearnerModel(model: model, store: store, now: now).fading == ["it:casa:n"])
        #expect(LearnerModel(model: model, store: store, now: days(60)).fading.isEmpty)
    }

    @Test func onlyThisLanguagesLookupsCount() throws {
        let model = try model()
        for (lemma, language) in [("it:casa:n", Language.it), ("de:Haus:n", .de)] {
            container.mainContext.insert(LookupEntry(query: "q", lemmaID: lemma, language: language))
        }
        #expect(Set(LearnerModel(model: model, store: store).strengths.keys) == ["it:casa:n"])
    }
}
