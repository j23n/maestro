import Foundation
import SwiftData
import Testing
import LanguageCore
import PackKit
import PracticeKit
import SRSKit
@testable import Maestro

@MainActor @Suite struct RememberStoreTests {
    let container = LearnerSchema.makeContainer(inMemory: true)
    let prefs = Preferences()

    var store: RememberStore { RememberStore(context: container.mainContext, prefs: prefs, content: nil) }

    func item() -> RememberItem {
        RememberItem.verbForm(lemmaID: "it:andare:v", formTag: "cond.pass.1p", surface: "saremmo andati")
            .inSentence(textID: "racconti-brevi-03", sentenceID: "s1", text: "Decise che saremmo andati a Bologna.",
                        translation: "He decided we would go to Bologna.",
                        ranges: [UTF16Range(start: 11, length: 7), UTF16Range(start: 19, length: 6)])
    }

    @Test func keepDeleteAndRestoreKeepOneCard() throws {
        let item = item()
        store.toggle(item)
        #expect(store.isKept(item.key))
        let card = try #require(store.cards(for: item.key).first)
        #expect(card.highlightRanges == "11:7,19:6")
        #expect(card.kind == "verbForm")

        store.toggle(item)
        #expect(!store.isKept(item.key))
        store.toggle(item)
        #expect(store.isKept(item.key))
        #expect(store.cards(for: item.key).count == 1)
    }

    @Test func cardsKeepTheirLanguageAndTheQueueShowsTheActiveOne() throws {
        prefs.language = .it
        let german = RememberItem.word(lemmaID: "de:Haus:n", senseID: "de:Haus:n#abcd", surface: "Haus")
        store.toggle(item())
        store.toggle(german)
        #expect(try #require(store.cards(for: german.key).first).language == "de")
        #expect(try #require(store.cards(for: item().key).first).language == "it")
        #expect(store.queue().map(\.itemKey) == [item().key])
    }

    @Test func reviewWritesALogAndASchedule() throws {
        let item = item()
        store.toggle(item)
        let card = try #require(store.cards(for: item.key).first)
        store.review(card, rating: .good, durationMs: 1200)
        #expect(store.logs(for: item.key).count == 1)
        let schedule = try #require(store.schedule(for: item.key))
        #expect(schedule.reps == 1)
        #expect(schedule.due > .now)
    }

    @Test func newItemsAreQueuedUpToTheDailyLimit() {
        prefs.newItemsPerDay = 1
        store.toggle(item())
        store.toggle(.grammar("future-in-the-past", surface: "saremmo andati"))
        #expect(store.queue().count == 1)
        prefs.newItemsPerDay = 10
    }

    @Test func mergePassLeavesCardsWithUnknownIDsAlone() {
        let context = container.mainContext
        for _ in 0..<2 {
            context.insert(Card(itemKey: "word|it:nuovo:adj|it:nuovo:adj#zzzz", kind: "word"))
        }
        try? context.save()
        store.mergePass()
        #expect(store.cards(for: "word|it:nuovo:adj|it:nuovo:adj#zzzz").count == 2)
    }

    @Test func cardsInALanguageThisBuildDoesNotKnowStayHidden() {
        prefs.language = .it
        let french = RememberItem.word(lemmaID: "fr:maison:n", senseID: "fr:maison:n#aaaa", surface: "maison")
        store.toggle(item())
        store.toggle(french)
        #expect(store.queue().map(\.itemKey) == [item().key])
        store.mergePass()
        #expect(store.cards(for: french.key).count == 1)
    }

    @Test func lookupHistoryIsCappedPerLanguage() {
        let context = container.mainContext
        let start = Date.now.addingTimeInterval(-10_000)
        for i in 0..<(205) {
            let entry = LookupEntry(query: "parola\(i)", lemmaID: "it:parola:n", language: .it)
            entry.lookedUpAt = start.addingTimeInterval(Double(i))
            context.insert(entry)
        }
        for i in 0..<3 {
            context.insert(LookupEntry(query: "wort\(i)", lemmaID: "de:Wort:n", language: .de))
        }
        try? context.save()
        store.mergePass()
        let all = (try? context.fetch(FetchDescriptor<LookupEntry>())) ?? []
        #expect(all.filter { $0.language == "it" }.count == 200)  // MergeRules.lookupCap
        #expect(all.filter { $0.language == "de" }.count == 3)
    }

    @Test func italianKeepsThePreferenceKeysOlderBuildsRead() {
        #expect(Preferences.key("level", .it) == "level")
        #expect(Preferences.key("newItemsPerDay", .it) == "newItemsPerDay")
        #expect(Preferences.key("level", .de) == "level.de")
    }

    @Test func gotItTakesAPageOffRememberUntilTheNextMiss() throws {
        let json = """
        {"id": "t", "title": "T", "level": "A2", "collection": "c", "questions": [],
         "blocks": [{"type": "prose", "text": "Era tardi.", "sentences": [
           {"id": "s1", "r": [0, 10], "text": "Era tardi.", "translation": "It was late.", "tokens": []}]}],
         "drills": [{"id": "d1", "key": "k1", "kind": "gap", "recipe": "form", "topic": "imperfetto", "sentence": "s1",
                     "prompt": "", "strand": "grammar", "r": [0, 3]}]}
        """
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        let drill = try #require(text.drills?.first)
        let start = Date.now.addingTimeInterval(-10_000)
        func items() -> [RevisitItem] { store.revisitItems(language: .it) { $0 == "t" ? text : nil } }

        store.recordDrill(textID: "t", drill: drill, outcome: .afterHint, at: start)
        #expect(items().map(\.page) == [.grammar("imperfetto")])
        store.dismissRevisit(.grammar("imperfetto"), at: start.addingTimeInterval(60))
        store.dismissRevisit(.grammar("imperfetto"), at: start.addingTimeInterval(120))
        #expect(items().isEmpty)
        #expect((try? container.mainContext.fetch(FetchDescriptor<RevisitDismissal>()))?.count == 1)
        store.recordDrill(textID: "t", drill: drill, outcome: .shown, at: start.addingTimeInterval(180))
        #expect(items().count == 1)
    }

    @Test func stepsFollowReadingAnswersAndPractise() throws {
        let json = """
        {"id": "t", "title": "T", "level": "A2", "collection": "c", "blocks": [],
         "questions": [{"id": "q1", "type": "yesNoNotStated", "prompt": "", "promptEN": "", "answer": "yes", "answerSentences": []}],
         "drills": [{"id": "d1", "key": "k1", "kind": "gap", "recipe": "word-recall", "topic": "words", "sentence": "s1",
                     "prompt": "", "strand": "words"}]}
        """
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        func next() -> TextSteps.Next { store.steps(of: text, introduces: []).next }

        #expect(next() == .startReading)
        store.updateProgress(textID: "t", position: 0.4)
        #expect(next() == .continueReading)
        store.finishReading(textID: "t")
        #expect(next() == .practise(.questions))
        store.recordAnswer(textID: "t", questionID: "q1", choice: 0)
        #expect(store.answeredQuestions(textID: "t") == ["q1"])
        #expect(next() == .practise(.words))
        store.logStep(textID: "t", .words, skipped: true)
        #expect(next() == .practiseAgain)
        #expect(store.steps(of: text, introduces: []).skipped == [.words])
    }

    @Test func aBegunLessonIsNeverLostFromToday() throws {
        let json = """
        {"id": "t", "title": "T", "level": "A2", "collection": "c", "blocks": [],
         "questions": [{"id": "q1", "type": "yesNoNotStated", "prompt": "", "promptEN": "", "answer": "yes", "answerSentences": []}]}
        """
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        func next() -> TextSteps.Next { store.steps(of: text, introduces: []).next }

        store.updateProgress(textID: "t", position: 0.01)
        #expect(next() == .continueReading)
        let progress = try #require(store.progress(for: "t"))
        #expect(progress.finishedAt == nil)
        let begun = try #require(store.progressByText()["t"])
        #expect(begun.updatedAt == progress.updatedAt)
    }

    @Test func missedDrillsComeBack() throws {
        prefs.language = .it
        let json = """
        {"id": "t", "title": "T", "level": "A2", "collection": "c",
         "blocks": [{"type": "prose", "text": "Era tardi.", "sentences": [
           {"id": "s1", "r": [0, 10], "text": "Era tardi.", "translation": "It was late.", "tokens": []}]}],
         "questions": [],
         "drills": [{"id": "d1", "key": "k1", "kind": "gap", "recipe": "verb-gap", "topic": "imperfetto", "sentence": "s1",
                     "prompt": "", "strand": "grammar"}]}
        """
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        let day: TimeInterval = 24 * 60 * 60
        func due() -> Int { store.reviewCount { _ in text }.practice }
        func reviewed() -> [Bool] { store.reviewedPractice { _ in text }.map(\.gotIt) }

        let drill = try #require(text.practice.first)
        store.recordDrill(textID: "t", drill: drill, outcome: .shown, at: .now.addingTimeInterval(-2 * day))
        #expect(due() == 1 && reviewed().isEmpty)
        store.recordDrill(textID: "t", drill: drill, outcome: .shown)
        #expect(due() == 0 && reviewed() == [false])
        store.recordDrill(textID: "t", drill: drill, outcome: .firstTry)
        #expect(due() == 0 && reviewed() == [true])
    }

    @Test func lookUpOffersTheTextsOpenedLast() {
        prefs.language = .it
        store.finishReading(textID: "read")
        store.updateProgress(textID: "reading", position: 0.4)
        store.updateProgress(textID: "opened", position: 0)
        store.updateProgress(textID: "gone", position: 0.5)
        let recent = store.recentTexts(limit: 3) { $0 != "gone" }
        #expect(recent.map(\.id) == ["reading", "read"])
        #expect(recent.map(\.line) == ["reading now", "read today"])
    }

    @Test func answeringAnOlderTextsQuestionsDoesNotOpenIt() {
        prefs.language = .it
        store.finishReading(textID: "read")
        store.updateProgress(textID: "reading", position: 0.4)
        func recent() -> [String] { store.recentTexts(limit: 3) { _ in true }.map(\.id) }
        store.recordAnswer(textID: "read", questionID: "q1", choice: 0)
        #expect(recent() == ["reading", "read"])
        store.logStep(textID: "read", .words, skipped: true)
        #expect(recent() == ["reading", "read"])
        store.logStep(textID: "read", .listen)
        #expect(recent() == ["read", "reading"])
    }

    @Test func closingPractiseLeavesTheReaderItCameFromToo() {
        let page = Route.page("t"), reader = Route.text("t"), practise = Route.practice("t")
        #expect([page, reader, practise].closingPractice("t") == [page])
        #expect([page, practise].closingPractice("t") == [page])
        // Out of the reader opened from a question, all the way back to the page.
        #expect([page, practise, reader, practise].closingPractice("t") == [page])
        #expect([page, reader].closingPractice("t") == [page, reader])
    }

    @Test func switchingStepsKeepsTheWayBack() {
        let page = Route.page("t"), reader = Route.text("t"), listen = Route.listen("t")
        #expect([page, reader].switching(to: listen) == [page, listen])
        #expect([reader].switching(to: listen) == [listen])
    }

    @Test func schedulesWithTheSameKeyDoNotCrash() {
        for reps in [1, 3] {
            let state = ScheduleState(itemKey: "word|it:casa:n")
            state.reps = reps
            container.mainContext.insert(state)
        }
        #expect(store.allSchedules().mapValues(\.reps) == ["word|it:casa:n": 3])
    }

    @Test func answersAreRecorded() throws {
        store.recordAnswer(textID: "t", questionID: "q1", choice: 2)
        let progress = try #require(store.progress(for: "t"))
        #expect(progress.answersJSON.contains("\"q1\""))
    }
}
